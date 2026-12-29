import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services as Services
import qs.components as Components
import qs.ui
// Fenêtre flottante en haut à droite : toasts de notifications
// (auto-dismiss) + OSD volume/luminosité (bref, disparaît seul).
// Une seule PanelWindow par écran, réutilisée pour les deux usages.

PanelWindow {
    id: root
    screen: Quickshell.screens[0] ?? null
    WlrLayershell.namespace: "lumishell-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    exclusiveZone: 0

    anchors { top: true; right: true }
    // sous la barre si elle est en haut, sinon collé au bord haut
    margins { top: Services.Theme.barBottom ? 10 : 52; right: 8 }
    implicitWidth: 320
    // Nombre de toasts réellement affichés (source de vérité pour le
    // garde-fou ci-dessous, plutôt que de dépendre du layout de col).
    readonly property int visibleCount: Services.NotificationsX.visibleToasts.length
    // La surface n'est mappée QUE s'il y a au moins un toast : avant, elle
    // restait toujours présente avec une hauteur "0" (que layer-shell
    // n'applique pas toujours : la surface gardait sa dernière taille) et
    // un mask basculé null <-> Region vide (changement que Quickshell ne
    // propage pas toujours). Résultat : un rectangle fantôme invisible en
    // haut à droite qui mangeait les clics. Maintenant : fenêtre démappée
    // quand vide, et mask permanent limité aux toasts réellement affichés.
    visible: visibleCount > 0
    implicitHeight: Math.max(1, col.implicitHeight)
    mask: Region { item: col }
    color: "transparent"

    Column {
        id: col
        width: parent.width
        spacing: 8

        Repeater {
            // Model par id stable (pas par tranche du tableau history qui
            // mute à chaque dismiss) : évite que Repeater recrée tous les
            // delegates restants -> boucle infinie de toasts qui réapparaissent.
            model: Services.NotificationsX.visibleToasts

            delegate: Components.GlassCard {
                id: toast
                width: col.width
                // Hauteur adaptative : au moins 64px, mais grandit si le
                // corps de la notification est long (maximumLineCount:2
                // sur le Text plus bas borne malgré tout la croissance).
                height: Math.max(64, textCol.implicitHeight + 24)
                borderOpacity: 0.12
                Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                // Entrée JS plate (jamais l'objet Notification natif) :
                // ne peut pas devenir null sous nos pieds.
                readonly property var entry: modelData
                property bool dismissed: false
                property bool dismissRequested: false
                property bool activateRequested: false
                x: dismissed ? width + 40 : 0
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.InCubic } }

                // Le tableau history n'a pas d'identité stable par
                // élément (Repeater sur un simple Array réinstancie les
                // delegates par position dès qu'un toast au milieu de
                // la liste est retiré, malgré ce que suggérait le
                // commentaire du modèle ci-dessus). Un delegate recréé
                // pour la MÊME notification (déjà affichée depuis un
                // moment) ne doit pas relancer un plein cycle de 5s —
                // on calcule le temps restant depuis le vrai timestamp
                // de la notification plutôt que de repartir de zéro à
                // chaque (re)création.
                // (un toast avec code 2FA reste 15 s : le temps de le copier)
                readonly property int lifeMs: entry?.code ? 15000 : 5000
                // Critique : reste jusqu'à ce qu'on clique dessus (norme freedesktop)
                readonly property bool sticky: entry?.critical ?? false
                readonly property int remainingMs: Math.max(0, lifeMs - (Date.now() - (entry?.timestamp ?? Date.now())))

                Component.onCompleted: {
                    if (toast.sticky) return;
                    if (toast.remainingMs <= 0) {
                        toast.dismissed = true;
                    } else {
                        autoDismissTimer.interval = toast.remainingMs;
                        autoDismissTimer.start();
                    }
                }

                // fin du survol : le temps qui restait, au moins 2 s
                function resume() {
                    if (toast.dismissed || toast.sticky) return;
                    const left = toast.lifeMs - (Date.now() - (toast.entry?.timestamp ?? 0));
                    autoDismissTimer.interval = codeBtn.copied ? 1200 : Math.max(2000, left);
                    autoDismissTimer.restart();
                }

                Timer {
                    id: autoDismissTimer
                    interval: 5000
                    onTriggered: toast.dismissed = true
                }
                Timer {
                    running: toast.dismissed && !toast.dismissRequested
                    interval: 230
                    onTriggered: {
                        toast.dismissRequested = true;
                        // Fin du toast seulement : la notif reste dans
                        // l'historique du panneau central (avant, dismiss()
                        // la supprimait aussi de l'historique).
                        if (toast.activateRequested) Services.NotificationsX.activate(toast.entry);
                        else Services.NotificationsX.hideToast(toast.entry);
                    }
                }

                Row {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    Column {
                        id: textCol
                        width: parent.width
                        spacing: 2
                        Text {
                            visible: text !== ""
                            // "×3" : même message reçu plusieurs fois, fusionné
                            text: (toast.entry?.appName ?? "") + ((toast.entry?.count ?? 1) > 1 ? "  ×" + toast.entry.count : "")
                            color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.DemiBold
                            elide: Text.ElideRight; width: parent.width
                        }
                        Text { text: toast.entry?.summary ?? ""; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; width: parent.width }
                        Text { visible: text !== ""; text: toast.entry?.body ?? ""; color: Services.Theme.textDim; font.pixelSize: 11; elide: Text.ElideRight; width: parent.width; maximumLineCount: 2; wrapMode: Text.Wrap }
                    }
                }

                // Gauche : action par défaut de l'app (ouvre la conversation…)
                // Droit : ferme la notif. Survol : met le minuteur en pause.
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: toast.sticky || toast.entry?.hasDefaultAction ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onEntered: autoDismissTimer.stop()
                    onExited: toast.resume()
                    onClicked: (mouse) => {
                        toast.activateRequested = mouse.button === Qt.LeftButton && (toast.entry?.hasDefaultAction ?? false);
                        if (mouse.button === Qt.RightButton) toast.dismissRequested = true;
                        toast.dismissed = true;
                        // en dernier : retire l'entrée, donc détruit ce toast
                        if (mouse.button === Qt.RightButton) Services.NotificationsX.dismiss(toast.entry);
                    }
                }

                // Code 2FA détecté : bouton « copier » (au-dessus du MouseArea)
                Rectangle {
                    id: codeBtn
                    visible: !!toast.entry?.code
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 10
                    height: 26
                    width: codeRow.implicitWidth + 18
                    radius: Services.Theme.radiusS
                    property bool copied: false
                    color: Qt.rgba(Services.Theme.accent.r, Services.Theme.accent.g, Services.Theme.accent.b, codeMa.containsMouse ? 0.32 : 0.20)
                    Row {
                        id: codeRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text { text: parent.parent.copied ? "󰄬" : "󰆏"; color: Services.Theme.accent; font.pixelSize: 13 }
                        Text {
                            text: parent.parent.copied ? "Copié" : (toast.entry?.code ?? "")
                            color: Services.Theme.text; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 1
                        }
                    }
                    MouseArea {
                        id: codeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: if (!codeBtn.copied) autoDismissTimer.stop()
                        onExited: toast.resume()
                        onClicked: {
                            autoDismissTimer.stop();   // attend la réponse de wl-copy
                            Services.NotificationsX.copyCode(toast.entry);
                        }
                    }
                    Connections {
                        target: Services.NotificationsX
                        function onCodeCopied(uid, ok) {
                            if (uid !== toast.entry?.uid) return;
                            codeBtn.copied = ok;
                            if (ok && !toast.sticky) {
                                autoDismissTimer.interval = 1200;
                                autoDismissTimer.restart();
                            } else if (!codeMa.containsMouse) toast.resume();
                        }
                    }
                }
            }
        }
    }
}
