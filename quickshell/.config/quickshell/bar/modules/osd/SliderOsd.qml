import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services as Services
import qs.components as Components
import qs.ui
// OSD bref pour volume/luminosité, apparaît en bas centré et disparaît
// automatiquement après 1.4s d'inactivité sur la valeur.

PanelWindow {
    id: root
    screen: Quickshell.screens[0] ?? null
    WlrLayershell.namespace: "lumishell-slider-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    exclusiveZone: 0

    anchors { bottom: true }
    margins { bottom: 90 }
    // Largeur adaptative au contenu : le Row interne (icône + barre)
    // pilote implicitWidth plutôt qu'une valeur fixe arbitraire.
    implicitWidth: Math.max(220, row.implicitWidth + 32)
    implicitHeight: 56
    color: "transparent"
    // OSD purement visuel : il ne doit JAMAIS capter de clic. Avant, la
    // surface (220x56 en bas au centre) restait mappée en permanence sans
    // mask -> zone invisible qui bloquait les clics même OSD caché.
    mask: Region {}
    // démappée une fois le fondu de sortie terminé
    visible: root.shown || osdCard.opacity > 0

    property real value: 0
    property string icon: "󰕾"
    property bool shown: false

    function pulse(v, ic) {
        value = v;
        icon = ic;
        shown = true;
        hideTimer.restart();
    }

    Timer { id: hideTimer; interval: 1400; onTriggered: root.shown = false }

    Components.GlassCard {
        id: osdCard
        anchors.fill: parent
        opacity: root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 12
            width: parent.width - 32

            Text { text: root.icon; font.pixelSize: 18; color: Services.Theme.text }

            Rectangle {
                width: 140; height: 6; radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(1,1,1,0.1)
                Rectangle {
                    width: parent.width * root.value; height: parent.height; radius: 3
                    color: Services.Theme.accent
                    Behavior on width { NumberAnimation { duration: 100 } }
                }
            }
        }
    }

    // déclencheurs : volume (toute variation) et luminosité (réglage de l'utilisateur)
    Connections {
        target: Services.Audio
        function onVolumeChanged() { Qt.callLater(root._audioPulse) }
        function onMutedChanged() { Qt.callLater(root._audioPulse) }
        // autre sortie audio : son volume n'est pas un réglage de l'utilisateur
        function onSinkChanged() { audioSettle.restart() }
    }
    // Démarrage ou changement de sortie : le volume réel arrive après coup.
    // callLater ci-dessus : cette minuterie est relancée avant d'être consultée.
    Timer { id: audioSettle; interval: 700; running: true }
    function _audioPulse() {
        if (!audioSettle.running) root.pulse(Math.min(1, Services.Audio.volume), Services.Audio.muted ? "󰝟" : "󰕾");
    }
    // manquait : sans cette connexion, l'OSD ne se déclenchait jamais
    // pour la luminosité (molette sur BrightnessModule, ou popup) —
    // seul le volume faisait apparaître le slider flottant.
    Connections {
        target: Services.Brightness
        function onUserChanged() {
            root.pulse(Services.Brightness.level, Services.Brightness.level >= 0.66 ? "󰃠" : Services.Brightness.level >= 0.33 ? "󰃟" : "󰃞")
        }
    }
}
