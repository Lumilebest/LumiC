import QtQuick
import Quickshell.Io
import qs.services as Services
import qs.ui
// Action rapide : une tuile cliquable en bas d'un menu.
Rectangle {
    id: root
    property string icon: ""
    property string label: ""
    property var command: []
    signal triggered()
    function _run() { Services.Sounds.click(); root.triggered(); if (root.command.length > 0) proc.startDetached(); }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: root.label
    Keys.onSpacePressed: _run()
    Keys.onReturnPressed: _run()
    border.width: activeFocus ? 2 : 0
    border.color: Services.Theme.popupAccent

    implicitHeight: 46
    radius: Services.Theme.radius
    color: ma.containsMouse ? Services.Theme.surfaceHi : Services.Theme.surface
    Behavior on color { ColorAnimation { duration: 120 } }

    Process { id: proc; command: root.command }

    Row {
        anchors.centerIn: parent
        spacing: 8
        Text { text: root.icon; color: Services.Theme.popupAccent; font.pixelSize: 16; anchors.verticalCenter: parent.verticalCenter }
        Text { text: root.label; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        // détaché : le programme survit à la fermeture du menu
        onEntered: Services.Sounds.hover()
        onClicked: root._run()
    }
}
