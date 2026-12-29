import QtQuick
import Quickshell.Io
import qs.components as Components
import qs.services as Services
import qs.ui
Components.IconButton {
    id: root
    tip: ({ title: "Énergie · verrouiller, éteindre…", rows: [] })
    hue: Services.Theme.coral
    icon: "󰐥"
    active: Services.PopupManager.isOpenFor(root)
    onClicked: Services.PopupManager.toggleFor(root, powerPanelComponent, Services.Theme.menuS)

    Component {
        id: powerPanelComponent
        Column {
            spacing: 12
            width: 212

            Components.PanelHeader {
                kicker: "Session"
                title: "Allumé depuis " + upFile.label
                titleSize: 20
                FileView {
                    id: upFile
                    path: "/proc/uptime"
                    blockLoading: true
                    readonly property string label: {
                        const min = Math.floor((parseFloat(text()) || 0) / 60), h = Math.floor(min / 60);
                        return h >= 24 ? Math.floor(h / 24) + " j " + h % 24 + " h" : h > 0 ? h + " h " + String(min % 60).padStart(2, "0") : min + " min";
                    }
                }
            }

            Components.HintBanner {
                visible: Services.UpdatesX.updateRunning
                title: "Mise à jour en cours"
                text: "Veille, redémarrage et arrêt sont bloqués jusqu'à la fin."
            }

            Components.GlassCard {
                id: powerCard
                width: parent.width
                height: actionGrid.implicitHeight
                radius: Services.Theme.radius
                elevated: false
                glassOpacity: 0   // pas de carte englobante : les 4 blocs sont indépendants
                borderOpacity: 0.14

                // Blocs (icône + libellé) : 2 actions sans risque en haut, 3
                // destructrices en bas ; plutôt qu'une liste
                // de lignes empilées — plus "tableau de bord", et chaque
                // action a autant de place/poids visuel que les autres.
                Flow {
                    id: actionGrid
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: [
                            { l: "Verrouiller", i: "󰍁", c: ["sh", "-c", "qs -p \"$HOME/.config/quickshell/bar\" ipc call lock lock"], destructive: false },   // même verrou LumiShell que Super+L
                            { l: "Mettre en veille", i: "󰤄", c: ["systemctl", "suspend"], destructive: false },
                            { l: "Déconnexion", i: "󰍃", c: ["hyprctl", "dispatch", "hl.dsp.exit()"], destructive: true },
                            { l: "Redémarrer", i: "󰜉", c: ["systemctl", "reboot"], destructive: true },
                            { l: "Éteindre", i: "󰐥", c: ["systemctl", "poweroff"], destructive: true }
                        ]
                        delegate: Rectangle {
                            id: actionBlock
                            required property var modelData
                            width: Math.floor(modelData.destructive ? (powerCard.width - 16) / 3 : (powerCard.width - 8) / 2)
                            height: 96
                            radius: Services.Theme.radius

                            // Actions destructrices (déconnexion/redémarrage/extinction) :
                            // un premier clic arme une confirmation pendant 3s au lieu
                            // d'exécuter tout de suite — un clic malheureux sur le bloc
                            // ne doit pas fermer la session ou éteindre la machine.
                            property bool armed: false
                            property double armedAt: 0
                            // logind refuse ces actions pendant une mise à jour (inhibiteur
                            // posé par update-session.sh) : on le montre au lieu d'échouer
                            readonly property bool blocked: Services.UpdatesX.updateRunning && modelData.c[0] === "systemctl"
                            opacity: blocked ? 0.45 : 1
                            color: armed ? Qt.rgba(Services.Theme.danger.r, Services.Theme.danger.g, Services.Theme.danger.b, 0.18)
                                 : ma.containsMouse ? Services.Theme.bgAlt : Services.Theme.surface
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Timer {
                                id: disarmTimer
                                interval: 3000
                                onTriggered: actionBlock.armed = false
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: 8
                                width: parent.width - 10
                                Components.IconBadge {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    size: 40
                                    icon: actionBlock.armed ? "󰀦" : modelData.i
                                    on: actionBlock.armed
                                    tone: actionBlock.armed ? Services.Theme.danger : root.hue
                                }
                                Text {
                                    text: actionBlock.armed ? "Confirmer ?" : modelData.l
                                    color: actionBlock.armed ? Services.Theme.danger : Services.Theme.text
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    width: parent.width
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignHCenter
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                }
                            }
                            MouseArea {
                                id: ma
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: actionBlock.run()
                            }
                            activeFocusOnTab: true
                            // touche maintenue : la répétition ne doit pas armer puis confirmer
                            Keys.onSpacePressed: (e) => { if (!e.isAutoRepeat) run(); }
                            Keys.onReturnPressed: (e) => { if (!e.isAutoRepeat) run(); }
                            border.width: activeFocus ? 2 : 0
                            border.color: root.hue
                            function run() {
                                    if (actionBlock.blocked) return;
                                    // un double-clic ne vaut pas confirmation
                                    if (actionBlock.armed && Date.now() - actionBlock.armedAt < 500) return;
                                    if (!modelData.destructive || actionBlock.armed) {
                                        actionProc.command = modelData.c;
                                        // détaché : sinon fermer le menu tuerait la commande
                                        // en cours
                                        actionProc.startDetached();
                                        Services.PopupManager.close();
                                        actionBlock.armed = false;
                                        disarmTimer.stop();
                                    } else {
                                        actionBlock.armed = true;
                                        actionBlock.armedAt = Date.now();
                                        disarmTimer.restart();
                                    }
                            }

                            Process { id: actionProc; command: [] }
                        }
                    }
                }
            }
        }
    }
}
