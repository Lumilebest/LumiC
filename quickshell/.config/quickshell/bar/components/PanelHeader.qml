import QtQuick
import qs.services as Services
import qs.ui
// En-tête de menu, posé à même la matière : un petit libellé (kicker), l'info
// principale en grand (title), une précision (sub) ; les enfants se rangent à
// droite (interrupteur, bouton…).

Item {
    id: root
    property string kicker: ""
    property string title: ""
    property string sub: ""
    property int titleSize: 24
    property color accentColor: Services.Theme.popupAccent
    default property alias actions: slot.data

    width: parent ? parent.width : implicitWidth
    implicitWidth: 200
    implicitHeight: col.implicitHeight + 6

    Column {
        id: col
        anchors.left: parent.left; anchors.leftMargin: 8
        anchors.right: slot.left; anchors.rightMargin: slot.width > 0 ? 12 : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: -1
        Text {
            visible: text.length > 0
            width: parent.width; elide: Text.ElideRight
            text: root.kicker
            color: root.accentColor
            font.pixelSize: 13; font.weight: Font.Bold
        }
        Text {
            width: parent.width; elide: Text.ElideRight
            text: root.title
            color: Services.Theme.text
            font.pixelSize: root.titleSize; font.weight: Font.Bold
        }
        Text {
            visible: text.length > 0
            width: parent.width; elide: Text.ElideRight
            text: root.sub
            color: Services.Theme.textDim
            font.pixelSize: 12
        }
    }
    Row {
        id: slot
        anchors.right: parent.right; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
    }
}
