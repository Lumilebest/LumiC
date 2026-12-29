import QtQuick
import qs.services as Services
import qs.ui
// Ligne de métrique : libellé à gauche, valeur en gras à droite, fine
// jauge dessous (si bar >= 0). Largeur imposée par l'appelant.
Item {
    id: root
    property string label: ""
    property string value: ""
    property color valueColor: Services.Theme.text
    property real bar: -1          // 0..1 ; -1 = pas de jauge

    implicitHeight: root.bar >= 0 ? 32 : 20
    height: implicitHeight

    Text {
        id: valueText
        anchors.right: parent.right
        anchors.top: parent.top
        text: root.value
        color: root.valueColor
        font.pixelSize: 14
        font.weight: Font.Bold
        Behavior on color { ColorAnimation { duration: 200 } }
    }
    Text {
        anchors.left: parent.left
        anchors.right: valueText.left
        anchors.rightMargin: 8
        anchors.baseline: valueText.baseline
        text: root.label
        color: Services.Theme.textDim
        font.pixelSize: 11
        font.weight: Font.Bold
        elide: Text.ElideRight
    }
    Rectangle {
        visible: root.bar >= 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 5; radius: 3
        color: Services.Theme.surfaceHi
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, root.bar))
            height: parent.height; radius: 3
            color: root.valueColor
            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 200 } }
        }
    }
}
