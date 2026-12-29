import QtQuick
import qs.services as Services
import qs.ui
// champ de recherche
Rectangle {
    id: sf
    property alias text: sfInput.text
    property string placeholder: ""
    property color tone: Services.Theme.accent
    property bool busy: false
    signal edited(string text)
    signal accepted()
    function focusField() { sfInput.forceActiveFocus(); }
    height: 36; radius: Services.Theme.radiusS
    color: Services.Theme.bgAlt
    border.width: 1
    border.color: sfInput.activeFocus ? tone : Qt.rgba(1, 1, 1, 0.06)
    Behavior on border.color { ColorAnimation { duration: 140 } }
    Text {
        id: sfIcon
        anchors.left: parent.left; anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: "󰍉"; font.pixelSize: 14
        color: sf.busy || sfInput.activeFocus ? sf.tone : Services.Theme.textDim
    }
    TextInput {
        id: sfInput
        font.family: Services.Theme.fontFamily
        anchors.left: sfIcon.right; anchors.leftMargin: 9
        anchors.right: sfClear.visible ? sfClear.left : parent.right; anchors.rightMargin: sfClear.visible ? 6 : 12
        anchors.verticalCenter: parent.verticalCenter
        color: Services.Theme.text; font.pixelSize: 13
        selectByMouse: true; clip: true
        onTextEdited: sf.edited(text)
        // Échap vide d'abord le champ ; le menu ne se ferme qu'ensuite
        Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && text.length > 0
        Keys.onEscapePressed: event => {
            if (text.length > 0) { text = ""; sf.edited(""); event.accepted = true; }
            else event.accepted = false;
        }
        Keys.onReturnPressed: sf.accepted()
        Keys.onEnterPressed: sf.accepted()
    }
    Text {
        visible: sfInput.text.length === 0
        anchors.left: sfInput.left; anchors.right: parent.right; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: sf.placeholder; elide: Text.ElideRight
        color: Services.Theme.textDim; font.pixelSize: 12
    }
    Text {
        id: sfClear
        visible: sfInput.text.length > 0
        anchors.right: parent.right; anchors.rightMargin: 11
        anchors.verticalCenter: parent.verticalCenter
        text: "󰅖"; font.pixelSize: 14
        color: sfClearArea.containsMouse ? Services.Theme.text : Services.Theme.textDim
        MouseArea {
            id: sfClearArea; anchors.fill: parent; anchors.margins: -6
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: { sfInput.text = ""; sf.edited(""); sfInput.forceActiveFocus(); }
        }
    }
}
