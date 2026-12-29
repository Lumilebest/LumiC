import QtQuick
import qs.services as Services
import qs.ui
// bouton secondaire (icône + texte)
Rectangle {
    id: sb
    property string icon: ""
    property string label: ""
    property color tone: Services.Theme.text
    property bool filled: false
    property bool enabledBtn: true
    signal activated()
    activeFocusOnTab: enabledBtn
    Accessible.role: Accessible.Button
    Accessible.name: sb.label
    Keys.onSpacePressed: if (enabledBtn) activated()
    Keys.onReturnPressed: if (enabledBtn) activated()
    border.width: activeFocus ? 2 : 0
    border.color: Services.Theme.text
    implicitWidth: sbRow.implicitWidth + 22; implicitHeight: 32; radius: height / 2
    opacity: enabledBtn ? 1 : 0.45
    color: filled ? (sbArea.containsMouse ? Qt.lighter(tone, 1.12) : tone)
                  : (sbArea.containsMouse && enabledBtn ? Qt.lighter(Services.Theme.surfaceHi, 1.2) : Services.Theme.surfaceHi)
    Behavior on color { ColorAnimation { duration: 120 } }
    Row {
        id: sbRow
        anchors.centerIn: parent
        spacing: 6
        Text { visible: sb.icon !== ""; text: sb.icon; font.pixelSize: 13; color: sb.filled ? Services.Theme.bg : sb.tone; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: sb.label !== ""; text: sb.label; font.pixelSize: 12; font.weight: Font.Bold; color: sb.filled ? Services.Theme.bg : sb.tone; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea {
        id: sbArea; anchors.fill: parent; hoverEnabled: true
        enabled: sb.enabledBtn
        cursorShape: Qt.PointingHandCursor
        onClicked: sb.activated()
    }
}
