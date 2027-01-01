import QtQuick
import qs.components as Components
import qs.services as Services
import qs.modules.panels
import qs.ui
// Tuile Wi-Fi : jauge de signal à 4 barres dessinée (plus lisible qu'un
// glyphe), nom du réseau en gras, débit descendant discret.
Components.Pill {
    id: root
    hue: Services.Theme.sky
    implicitWidth: row.implicitWidth + 20
    active: Services.PopupManager.isOpenFor(root)
    onClicked: {
        if (!Services.PopupManager.isOpenFor(root)) Services.Network.scan();
        Services.PopupManager.toggleFor(root, wifiPanelComponent, Services.Theme.menuM);
    }
    Connections {
        target: Services.PopupManager
        function onMenuRequested(name) {
            if (name !== "wifi") return;
            Services.Network.scan();
            Services.PopupManager.openFor(root, wifiPanelComponent, Services.Theme.menuM);
        }
    }

    readonly property int wifiSignal: Services.Network.signalStrength ?? -1
    readonly property bool connected: Services.Network.wifiEnabled && !!Services.Network.currentSsid
    readonly property int level: !connected ? 0 : wifiSignal >= 75 ? 4 : wifiSignal >= 50 ? 3 : wifiSignal >= 25 ? 2 : 1
    readonly property color sigColor: !Services.Network.wifiEnabled ? Services.Theme.textDim
        : !connected ? Services.Theme.textDim
        : level <= 1 ? Services.Theme.warning
        : root.iconColor

    readonly property Component wifiPanelComponent: Services.Parts.panel("WifiPanel")

    // Barre : icône seule (signal). Réseau, débit et IP sont dans l'info-bulle.
    tip: ({
        title: Services.Network.activeUsb ? "USB · " + Services.Network.activeUsb.label
             : Services.Network.isEthernetActive ? "Ethernet · " + Services.Network.activeInterface
             : !Services.Network.wifiEnabled ? "Wi-Fi désactivé"
             : Services.Network.currentSsid || "Wi-Fi non connecté",
        rows: (root.connected || Services.Network.isEthernetActive ? [
            ["Débit", "↓ " + Services.Network.formatRate(Services.Network.downKBps) + "   ↑ " + Services.Network.formatRate(Services.Network.upKBps)],
            ["Adresse IP", Services.Network.localIp || "—"],
            ["Interface", Services.Network.activeInterface || "—"]
        ] : []).concat(root.connected && !Services.Network.isEthernetActive ? [["Signal", Services.Network.signalStrength + " %"]] : [])
    })

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 9

        // 4 barres de signal (inutiles quand la connexion passe par le câble)
        Row {
            visible: !Services.Network.isEthernetActive
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: 4
                delegate: Rectangle {
                    required property int index
                    width: 4; height: 6 + index * 3; radius: 1.5
                    anchors.bottom: parent.bottom
                    color: index < root.level ? root.sigColor : Qt.rgba(root.sigColor.r, root.sigColor.g, root.sigColor.b, 0.25)
                    Behavior on color { ColorAnimation { duration: 180 } }
                }
            }
        }

        // Câble (Ethernet, téléphone ou adaptateur USB) : la route ne passe pas par le Wi-Fi
        Text {
            visible: Services.Network.isEthernetActive
            text: !Services.Network.activeUsb ? "󰈀" : Services.Network.activeUsb.phone ? "󰄜" : "󰕓"
            color: root.iconColor
            font.pixelSize: 14
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
