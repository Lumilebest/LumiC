import QtQuick
import qs.services as Services
// Interrupteur unique du shell (toutes les bascules des menus).
// `on` est lié par l'appelant, qui change l'état dans onToggled.
Rectangle {
    id: root
    property bool on: false
    property color tint: Services.Theme.popupAccent
    signal toggled()

    width: 40; height: 22; radius: 11
    color: on ? tint : Services.Theme.surfaceHi
    border.width: activeFocus ? 2 : 0
    border.color: Services.Theme.text
    activeFocusOnTab: true
    Keys.onSpacePressed: toggled()
    Keys.onReturnPressed: toggled()
    Behavior on color { ColorAnimation { duration: 160 } }

    // les deux bords du bouton n'arrivent pas en même temps : il s'étire
    property real _l: on ? width - 19 : 3
    property real _r: on ? width - 3 : 19
    Behavior on _l { NumberAnimation { duration: root.on ? 340 : 150; easing.type: Easing.OutCubic } }
    Behavior on _r { NumberAnimation { duration: root.on ? 150 : 340; easing.type: Easing.OutCubic } }
    Rectangle {
        x: root._l
        width: root._r - root._l
        height: 16 - Math.max(0, width - 16) * 0.25
        radius: height / 2
        anchors.verticalCenter: parent.verticalCenter
        color: root.on ? Services.Theme.bg : Services.Theme.text
    }
    MouseArea {
        anchors.fill: parent; anchors.margins: -4
        cursorShape: Qt.PointingHandCursor
        onClicked: { Services.Sounds.toggle(); root.toggled(); }
    }
}
