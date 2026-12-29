import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
Components.Pill {
    id: root
    hue: Services.Theme.butter
    implicitWidth: row.implicitWidth + 24
    // sans écran réglable (PC fixe) : rien à afficher, sauf si le mode nuit est actif
    visible: Services.Brightness.available || Services.Brightness.state === "missing" || Services.NightLight.enabled
    active: Services.PopupManager.isOpenFor(root)
    onClicked: Services.PopupManager.toggleFor(root, brightnessPanelComponent, Services.Theme.menuS)
    tip: ({
        title: "Luminosité",
        rows: [["Écran", Math.round(Services.Brightness.level * 100) + " %"],
               ["Mode nuit", Services.NightLight.enabled ? "activé" : "désactivé"],
               ["Molette", "ajuster"]]
    })

    // molette sur l'icône bar : ajustement rapide sans ouvrir le popup
    onWheelStep: (dir) => { if (Services.Brightness.available) Services.Brightness.setBrightness(Services.Brightness.level + dir * 0.05); }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: !Services.Brightness.available ? "󰽥" : Services.Brightness.level >= 0.66 ? "󰃠" : Services.Brightness.level >= 0.33 ? "󰃟" : "󰃞"
            font.pixelSize: 14
            color: root.iconColor
        }
        Text { visible: Services.Store.barPercent && Services.Brightness.available; anchors.verticalCenter: parent.verticalCenter; text: Math.round(Services.Brightness.level * 100) + "%"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold }
    }

    Component {
        id: brightnessPanelComponent
        Column {
            id: panel
            width: 312
            spacing: 12

            Components.PanelHeader {
                kicker: "Luminosité"
                title: Services.Brightness.available ? Math.round(Services.Brightness.level * 100) + "%" : "Écran externe"
                sub: Services.NightLight.enabled ? "Mode nuit · " + Math.round(Services.NightLight.temperature) + " K" : ""
            }

            Components.HintBanner {
                visible: Services.Brightness.state === "missing"
                critical: true
                title: "brightnessctl est introuvable"
                text: "Impossible de régler la luminosité :"
                command: "sudo pacman -S brightnessctl"
            }
            Components.HintBanner {
                visible: Services.Brightness.state === "denied"
                critical: true
                title: "Droits insuffisants pour régler la luminosité"
                text: "Ajoute-toi au groupe video, puis reconnecte-toi :"
                command: "sudo usermod -aG video $USER"
            }
            Components.HintBanner {
                visible: Services.Brightness.state === "nodevice"
                title: "Aucun écran réglable détecté"
                text: "brightnessctl ne trouve pas de rétroéclairage (normal sur un écran externe). Pour piloter un moniteur externe en DDC/CI :"
                command: "sudo pacman -S ddcutil"
            }

            // --- Tuile écran : valeur, curseur, préréglages ---
            Components.GlassTile {
                visible: Services.Brightness.available
                width: parent.width
                height: screenCol.implicitHeight + 32
                radius: Services.Theme.radius

                Column {
                    id: screenCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 12

                    Components.FlatSlider {
                        width: parent.width
                        value: Services.Brightness.level
                        tint: root.hue
                        step: 0.05
                        onMoved: (v) => Services.Brightness.setBrightness(v)
                    }

                    // préréglages : 4 tuiles égales, la plus proche est mise en avant
                    Row {
                        id: presets
                        width: parent.width
                        spacing: 8
                        readonly property real cellW: (width - spacing * 3) / 4
                        Repeater {
                            model: [25, 50, 75, 100]
                            delegate: Rectangle {
                                readonly property bool cur: Math.abs(Services.Brightness.level * 100 - modelData) < 6
                                width: presets.cellW; height: 34; radius: 17
                                color: cur ? root.hue : (presetArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt)
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData + "%"
                                    font.pixelSize: 12; font.weight: Font.Bold
                                    color: parent.cur ? Services.Theme.bg : Services.Theme.text
                                }
                                MouseArea {
                                    id: presetArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Brightness.setBrightness(modelData / 100)
                                }
                            }
                        }
                    }
                }
            }

            // --- Tuile mode nuit (filtre de température de couleur) ---
            Rectangle {
                id: nightTile
                visible: Services.NightLight.available
                width: parent.width
                height: visible ? nightCol.implicitHeight + 32 : 0
                radius: Services.Theme.radius
                color: Services.NightLight.enabled ? Qt.tint(Services.Theme.surface, Qt.rgba(Services.Theme.warning.r, Services.Theme.warning.g, Services.Theme.warning.b, 0.16)) : Services.Theme.surface

                Column {
                    id: nightCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 12

                    Item {
                        width: parent.width
                        height: 40

                        Components.IconBadge {
                            id: nightBadge
                            size: 40; icon: "󰽥"
                            on: Services.NightLight.enabled
                            tone: Services.NightLight.enabled ? Services.Theme.warning : Services.Theme.textDim
                        }
                        Column {
                            anchors.left: nightBadge.right
                            anchors.leftMargin: 12
                            anchors.right: nightSwitch.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text { text: "Mode nuit"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold }
                            Text {
                                text: Services.NightLight.enabled ? Math.round(Services.NightLight.temperature) + " K" : "Désactivé"
                                color: Services.NightLight.enabled ? Services.Theme.warning : Services.Theme.textDim
                                font.pixelSize: 12
                            }
                        }
                        Components.Switch {
                            id: nightSwitch
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            tint: Services.Theme.warning
                            on: Services.NightLight.enabled
                            onToggled: Services.NightLight.toggle()
                        }
                    }

                    Components.FlatSlider {
                        visible: Services.NightLight.enabled
                        width: parent.width
                        // échelle inversée : plus c'est chaud (bas), plus le curseur est à droite
                        value: 1 - ((Services.NightLight.temperature - 2500) / (6500 - 2500))
                        tint: Services.Theme.warning
                        step: 0.05
                        onMoved: (v) => Services.NightLight.setTemperature(6500 - v * 4000)
                    }
                }
            }
        }
    }
}
