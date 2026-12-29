import QtQuick
import qs.services as Services
import qs.ui
// Champ de formulaire : libellé, saisie, et œil pour les mots de passe.
Column {
    id: root
    property string label: ""
    property string placeholder: ""
    property bool secret: false
    property alias text: input.text
    signal accepted()
    function focusField() { input.forceActiveFocus(); }

    property bool _reveal: false
    width: parent ? parent.width : 200
    spacing: 4

    Text {
        visible: root.label.length > 0
        text: root.label
        color: Services.Theme.textDim
        font.pixelSize: 11; font.weight: Font.Bold
    }
    Rectangle {
        width: parent.width; height: 32; radius: Services.Theme.radiusS
        color: Services.Theme.bgAlt
        border.width: 1
        border.color: input.activeFocus ? Services.Theme.popupAccent : Qt.rgba(1, 1, 1, 0.06)
        Behavior on border.color { ColorAnimation { duration: 140 } }

        TextInput {
            id: input
            font.family: Services.Theme.fontFamily
            anchors.left: parent.left; anchors.leftMargin: 10
            anchors.right: eye.visible ? eye.left : parent.right; anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            color: Services.Theme.text; font.pixelSize: 12
            echoMode: root.secret && !root._reveal ? TextInput.Password : TextInput.Normal
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            selectByMouse: true; clip: true
            activeFocusOnTab: true
            onAccepted: root.accepted()
        }
        Text {
            visible: input.text.length === 0
            anchors.left: input.left; anchors.right: input.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.placeholder; elide: Text.ElideRight
            color: Services.Theme.textDim; opacity: 0.7; font.pixelSize: 12
        }
        Text {
            id: eye
            visible: root.secret
            anchors.right: parent.right; anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: root._reveal ? "󰈉" : "󰈈"
            color: eyeArea.containsMouse ? Services.Theme.text : Services.Theme.textDim
            font.pixelSize: 14
            MouseArea {
                id: eyeArea
                anchors.fill: parent; anchors.margins: -6
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: root._reveal = !root._reveal
            }
        }
    }
}
