import QtQuick
import Quickshell
import qs.components as Components
import qs.services as Services
import qs.ui
// Centre de contrôle : bascules rapides, volume, luminosité, capture
// d'écran et choix de l'écran de la barre.
Components.IconButton {
    id: root
    tip: ({ title: "Contrôles rapides", rows: [] })
    hue: Services.Theme.lavender
    icon: "󰒓"
    active: Services.PopupManager.isOpenFor(root)
    onClicked: Services.PopupManager.toggleFor(root, controlPanelComponent, Services.Theme.menuS)

    Component {
        id: controlPanelComponent
        Column {
            id: panel
            width: 312
            spacing: 10

            Components.PanelHeader { kicker: "Contrôle"; title: "Réglages rapides" }

            Components.HintBanner {
                visible: Services.SystemStats.warmedUp && !Services.NightLight.available
                title: "Filtre lumière bleue indisponible"
                text: "Ni wlsunset ni gammastep n'est installé (la tuile est masquée) :"
                command: "sudo pacman -S wlsunset"
            }

            // --- bascules : 2 colonnes de tuiles égales ---
            Grid {
                id: grid
                width: parent.width
                columns: 2
                spacing: 8
                readonly property real cellW: (width - spacing) / 2

                Components.ToggleTile {
                    width: grid.cellW
                    icon: Services.Network.wifiEnabled ? "󰤨" : "󰤭"
                    label: "Wi-Fi"
                    sub: !Services.Network.wifiEnabled ? "Désactivé" : (Services.Network.currentSsid || "Non connecté")
                    on: Services.Network.wifiEnabled
                    onToggled: Services.Network.toggleWifi()
                    hasMenu: true
                    onMenuRequested: Services.PopupManager.menuRequested("wifi")
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: "󰂯"
                    label: "Bluetooth"
                    sub: !Services.Network.btEnabled ? "Désactivé"
                         : (n => n === 0 ? "Aucun appareil" : n + (n > 1 ? " appareils" : " appareil"))(Services.Network.btDevices.filter(d => d.connected).length)
                    on: Services.Network.btEnabled
                    onToggled: Services.Network.toggleBluetooth()
                    hasMenu: true
                    onMenuRequested: Services.PopupManager.menuRequested("bluetooth")
                }
                Components.ToggleTile {
                    visible: Services.NightLight.available
                    width: visible ? grid.cellW : 0
                    height: visible ? implicitHeight : 0
                    icon: "󰽥"
                    label: "Mode nuit"
                    sub: Services.NightLight.enabled ? Math.round(Services.NightLight.temperature) + " K" : "Désactivé"
                    on: Services.NightLight.enabled
                    tint: Services.Theme.warning
                    onToggled: Services.NightLight.toggle()
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: "󰂛"
                    label: "Silence"
                    sub: Services.NotificationsX.dndEnabled ? "Notifications coupées" : "Désactivé"
                    on: Services.NotificationsX.dndEnabled
                    tint: Services.Theme.accent2
                    onToggled: Services.NotificationsX.setDnd(!Services.NotificationsX.dndEnabled, 0)
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: "󰊴"
                    label: "Mode jeu"
                    sub: Services.GameMode.perfMode ? "Effets coupés" : Services.GameMode.gameRunning ? "Jeu détecté" : "Désactivé"
                    on: Services.GameMode.perfMode
                    tint: Services.Theme.success
                    onToggled: Services.GameMode.toggle()
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: "󰂠"
                    label: "Silence auto"
                    sub: !Services.Store.autoQuiet ? "Désactivé"
                        : Services.NotificationsX.autoQuiet ? "Actif · " + Services.NotificationsX.autoQuietReason
                        : "Prêt"
                    on: Services.Store.autoQuiet
                    onToggled: Services.Store.autoQuiet = !Services.Store.autoQuiet
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: Services.Store.uiSounds ? "󰕾" : "󰖁"
                    label: "Sons"
                    sub: Services.Store.uiSounds ? "Clic et survol" : "Désactivés"
                    on: Services.Store.uiSounds
                    onToggled: Services.Store.uiSounds = !Services.Store.uiSounds
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: Services.Idle.enabled ? "󰒲" : "󰅶"
                    label: "Veille auto"
                    sub: Services.Idle.enabled ? "Activée" : "Écran allumé"
                    on: Services.Idle.enabled
                    onToggled: Services.Idle.toggle()
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: "󰏰"
                    label: "Chiffres"
                    sub: Services.Store.barPercent ? "Affichés" : "Masqués"
                    on: Services.Store.barPercent
                    onToggled: Services.Store.barPercent = !Services.Store.barPercent
                }
                Components.ToggleTile {
                    width: grid.cellW
                    icon: Services.Store.barBottom ? "󱂩" : "󱔓"
                    label: "Barre en bas"
                    sub: Services.Store.barBottom ? "Activée" : "En haut"
                    on: Services.Store.barBottom
                    // le menu est ancré à la barre : on le ferme avant qu'elle bouge
                    onToggled: { Services.PopupManager.close(); Services.Store.barBottom = !Services.Store.barBottom; }
                }
            }

            // --- curseurs ---
            Components.GlassTile {
                width: parent.width
                height: sliders.implicitHeight + 28
                radius: Services.Theme.radius

                Column {
                    id: sliders
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.top: parent.top; anchors.margins: 14
                    spacing: 12

                    Repeater {
                        model: [{ k: "vol", icon: "󰕾", label: "Volume" }]
                            .concat(Services.Brightness.available ? [{ k: "bri", icon: "󰃠", label: "Luminosité" }] : [])
                        delegate: Item {
                            id: srow
                            required property var modelData
                            readonly property bool isVol: modelData.k === "vol"
                            readonly property real val: isVol ? Services.Audio.volume : Services.Brightness.level
                            width: sliders.width; height: 24

                            Text {
                                id: sIcon
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: srow.isVol && Services.Audio.muted ? "󰝟" : srow.modelData.icon
                                font.pixelSize: 16
                                color: srow.isVol && Services.Audio.muted ? Services.Theme.textDim : root.hue
                                MouseArea {
                                    anchors.fill: parent; anchors.margins: -5
                                    enabled: srow.isVol
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Services.Audio.toggleMute()
                                }
                            }
                            Components.FlatSlider {
                                anchors.left: sIcon.right; anchors.leftMargin: 12
                                anchors.right: sVal.left; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                value: srow.val
                                step: 0.05
                                tint: srow.isVol && Services.Audio.muted ? Services.Theme.textDim : root.hue
                                onMoved: (v) => { if (srow.isVol) Services.Audio.setVolume(v); else Services.Brightness.setBrightness(v); }
                            }
                            Text {
                                id: sVal
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                horizontalAlignment: Text.AlignRight
                                text: Math.round(srow.val * 100) + "%"
                                font.pixelSize: 13; font.weight: Font.Bold
                                color: Services.Theme.text
                            }
                        }
                    }
                }
            }

            Row {
                width: parent.width
                spacing: 8
                Components.ActionTile {
                    width: grid.cellW
                    icon: "󰏗"
                    label: "Paquets"
                    onTriggered: Services.UpdatesX.openRequested()
                }

                // capture d'écran : zone, copiée + enregistrée
                Components.ActionTile {
                    width: grid.cellW
                    icon: "󰹑"
                    label: "Capturer"
                    command: ["sh", "-c",
                        "f=\"$HOME/Pictures/Screenshots/$(date +%F_%H-%M-%S).png\"; mkdir -p \"$(dirname \"$f\")\"; sleep 0.3; g=$(slurp) || exit 0; grim -g \"$g\" \"$f\" && wl-copy < \"$f\" && notify-send 'Capture enregistrée' \"$f\""]
                    onTriggered: Services.PopupManager.close()
                }
            }

            // aide-mémoire (modules/launcher/CommandSheet.qml)
            Components.ActionTile {
                width: parent.width
                icon: "󰆍"
                label: "Commandes Linux"
                onTriggered: Services.PopupManager.menuRequested("commands")
            }

            // --- écran de la barre (seulement s'il y a un choix) ---
            Components.GlassTile {
                visible: Quickshell.screens.length > 1
                width: parent.width
                height: visible ? 40 + Quickshell.screens.length * 36 : 0
                radius: Services.Theme.radius

                Column {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 4

                    Text { text: "Écran de la barre"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold; leftPadding: 4; height: 20 }

                    Repeater {
                        model: Quickshell.screens
                        delegate: Rectangle {
                            readonly property bool sel: Services.Store.barScreenName === modelData.name
                                      // aucun choix, ou écran choisi débranché : la barre est sur le premier
                                      || (index === 0 && !Quickshell.screens.some(s => s.name === Services.Store.barScreenName))
                            width: parent.width; height: 32; radius: Services.Theme.radiusS
                            color: sel ? root.hue : (screenMa.containsMouse ? Services.Theme.surfaceHi : "transparent")
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.name + " (" + modelData.width + "×" + modelData.height + ")"
                                font.pixelSize: 12
                                color: parent.sel ? Services.Theme.bg : Services.Theme.text
                            }
                            MouseArea {
                                id: screenMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                // la barre est recréée sur l'autre écran : fermer le menu avant,
                                // sinon il reste ouvert sans ancre et capte les clics
                                onClicked: { const n = modelData.name; Services.PopupManager.close(); Services.Store.barScreenName = n; }
                            }
                        }
                    }
                }
            }
        }
    }
}
