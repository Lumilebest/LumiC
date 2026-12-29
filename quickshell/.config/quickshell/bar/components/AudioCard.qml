import QtQuick
import qs.services as Services
import qs.components as Components
import qs.ui
// Carte audio : bouton de coupure, curseur et valeur sur une ligne, puis
// sélecteur de périphérique.
GlassTile {
    id: root

    property string title: ""
    property string icon: ""
    property string iconMuted: ""
    property color tint: Services.Theme.popupAccent
    property bool muted: false
    property real volume: 0
    property string deviceName: ""
    property var devices: []
    property var currentId: undefined
    property bool expanded: false

    signal volumeRequested(real v)
    signal muteToggled()
    signal devicePicked(var dev)

    radius: Services.Theme.radius
    implicitHeight: col.implicitHeight + 32

    function tinted(a) { return Qt.rgba(tint.r, tint.g, tint.b, a); }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 16
        spacing: 12

        // --- couper, curseur, valeur ---
        Item {
            width: parent.width
            height: 36
            Components.RoundButton {
                id: muteBtn
                name: root.title + (root.muted ? " : réactiver" : " : couper")
                icon: root.muted ? root.iconMuted : root.icon
                tone: root.muted ? Services.Theme.danger : root.tint
                on: true
                onActivated: root.muteToggled()
            }
            Text {
                id: cardTitle
                anchors.left: muteBtn.right; anchors.leftMargin: 12
                anchors.top: parent.top; anchors.topMargin: -2
                text: root.muted ? root.title + " · muet" : root.title
                color: Services.Theme.textDim
                font.pixelSize: 12; font.weight: Font.Bold
            }
            Text {
                anchors.right: parent.right
                anchors.baseline: cardTitle.baseline
                text: Math.round(root.volume * 100) + "%"
                color: root.muted ? Services.Theme.textDim : Services.Theme.text
                font.pixelSize: 13; font.weight: Font.Bold
            }
            Components.FlatSlider {
                anchors.left: cardTitle.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                value: root.volume
                tint: root.muted ? Services.Theme.textDim : root.tint
                onMoved: (v) => root.volumeRequested(v)
            }
        }

        // --- périphérique ---
        Rectangle {
            width: parent.width
            height: 34; radius: Services.Theme.radiusS
            activeFocusOnTab: true
            Keys.onSpacePressed: root.expanded = !root.expanded
            Keys.onReturnPressed: root.expanded = !root.expanded
            border.width: activeFocus ? 2 : 0
            border.color: Services.Theme.text
            Accessible.role: Accessible.Button
            Accessible.name: "Périphérique : " + root.deviceName
            color: selArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt

            Text {
                anchors.left: parent.left
                anchors.right: chevron.left
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                text: root.deviceName
                color: Services.Theme.text
                font.pixelSize: 12
                elide: Text.ElideRight
            }
            Text {
                id: chevron
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: root.expanded ? "󰅃" : "󰅀"
                color: Services.Theme.textDim
                font.pixelSize: 14
            }
            MouseArea {
                id: selArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.expanded = !root.expanded
            }
        }

        Column {
            width: parent.width
            spacing: 4
            visible: root.expanded

            Repeater {
                // modèle = nombre de lignes : les délégués sont conservés et juste
                // mis à jour quand la liste est rafraîchie (au lieu d'être tous
                // détruits/recréés toutes les quelques secondes -> clignotement,
                // survol perdu, animations de largeur jamais jouées).
                model: (root.devices || []).length
                delegate: Rectangle {
                    required property int index
                    readonly property var modelData: { const l = root.devices || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                    id: dev
                    readonly property bool isCurrent: root.currentId !== undefined && root.currentId === modelData.id
                    width: parent.width
                    height: 32
                    activeFocusOnTab: true
                    Keys.onSpacePressed: { root.devicePicked(modelData); root.expanded = false; }
                    Keys.onReturnPressed: { root.devicePicked(modelData); root.expanded = false; }
                    border.width: activeFocus ? 2 : 0
                    border.color: Services.Theme.text
                    radius: Services.Theme.radiusS
                    color: isCurrent ? root.tinted(0.22) : (devArea.containsMouse ? Services.Theme.surfaceHi : "transparent")

                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: Services.Audio.deviceLabel(modelData)
                        color: dev.isCurrent ? Services.Theme.text : Services.Theme.textDim
                        font.pixelSize: 12
                        font.weight: (dev.isCurrent) ? Font.Bold : Font.Medium
                        elide: Text.ElideRight
                    }
                    MouseArea {
                        id: devArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { root.devicePicked(modelData); root.expanded = false; }
                    }
                }
            }
        }
    }
}
