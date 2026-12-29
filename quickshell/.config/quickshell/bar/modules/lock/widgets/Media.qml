import QtQuick
import Quickshell.Widgets
import qs.services as Services
import qs.components as Components
import qs.ui
Components.GlassCard {
    id: root
    readonly property bool shown: Services.MediaX.title !== ""
    // Titre, artiste et pochette sont lisibles par n'importe qui devant
    // l'écran : affichés seulement si config/lock.json a "showMediaTitle": true
    readonly property bool details: Services.LockConfig.showMediaTitle ?? false
    implicitWidth: row.implicitWidth + 32
    implicitHeight: 84
    radius: Services.Theme.radius
    borderOpacity: 0.16
    Behavior on implicitWidth { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 14

        ClippingRectangle {
            visible: root.details
            width: 56; height: 56; radius: Services.Theme.radiusS
            color: Services.Theme.surfaceHi
            Image {
                anchors.fill: parent
                source: root.details ? Services.MediaX.artUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize: Qt.size(112, 112)
            }
        }

        Column {
            id: textCol
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            // Largeur adaptative au contenu : entre 120 (titre très
            // court, évite une carte qui paraît vide) et 320 (titre
            // très long, au-delà duquel elide prend le relais plutôt
            // que d'élargir indéfiniment la carte sur l'écran de
            // verrouillage).
            readonly property real naturalWidth: Math.max(titleText.contentWidth, artistText.contentWidth)
            width: Math.max(120, Math.min(320, naturalWidth))
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            Text {
                id: titleText
                width: textCol.width; elide: Text.ElideRight
                text: root.details ? Services.MediaX.title : Services.MediaX.playing ? "Lecture en cours" : "En pause"
                color: Services.Theme.text; font.pixelSize: 15
            }
            Text {
                id: artistText
                width: textCol.width; elide: Text.ElideRight
                visible: root.details
                text: Services.MediaX.artist
                color: Services.Theme.textDim; font.pixelSize: 13
            }
        }

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Repeater {
                model: [
                    { icon: "󰒮", act: "previous" },
                    { icon: Services.MediaX.playing ? "󰏤" : "󰐊", act: "playPause" },
                    { icon: "󰒭", act: "next" }
                ]
                Text {
                    required property var modelData
                    text: modelData.icon
                    color: Services.Theme.accent
                    font.pixelSize: 24
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        onClicked: Services.MediaX[parent.modelData.act]()
                    }
                }
            }
        }
    }
}
