import QtQuick
import qs.services as Services
import qs.ui
// Tuile à bascule du centre de contrôle : icône, nom, état.
Rectangle {
    id: root

    property string icon: ""
    property string label: ""
    property string sub: ""
    property bool on: false
    property color tint: Services.Theme.popupAccent
    signal toggled()
    // flèche à droite ouvrant le menu complet (Wi-Fi, Bluetooth)
    property bool hasMenu: false
    signal menuRequested()

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: root.label + (root.on ? " : activé" : " : désactivé")
    Keys.onSpacePressed: toggled()
    Keys.onReturnPressed: toggled()
    border.width: activeFocus ? 2 : 0
    border.color: Services.Theme.text

    implicitHeight: 64
    radius: Services.Theme.radius
    color: ma.containsMouse ? Services.Theme.surfaceHi : on ? Qt.tint(Services.Theme.surface, Qt.rgba(tint.r, tint.g, tint.b, 0.16)) : Services.Theme.surface
    Behavior on color { ColorAnimation { duration: 160 } }

    IconBadge {
        id: badge
        anchors.left: parent.left; anchors.leftMargin: 11
        anchors.verticalCenter: parent.verticalCenter
        size: 36
        icon: root.icon
        on: root.on
        tone: root.on ? root.tint : Services.Theme.textDim
    }
    Column {
        anchors.left: badge.right; anchors.leftMargin: 10
        anchors.right: root.hasMenu ? menuBtn.left : parent.right; anchors.rightMargin: root.hasMenu ? 2 : 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        Text {
            width: parent.width
            text: root.label
            font.pixelSize: 13; font.weight: Font.Bold
            color: Services.Theme.text
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: root.sub
            font.pixelSize: 11
            color: root.on ? root.tint : Services.Theme.textDim
            elide: Text.ElideRight
        }
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: Services.Sounds.hover()
        onClicked: { Services.Sounds.toggle(); root.toggled(); }
    }
    Rectangle {
        id: menuBtn
        visible: root.hasMenu
        anchors.right: parent.right; anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        width: 20; height: 40; radius: Services.Theme.radiusS
        color: menuMa.containsMouse ? Qt.rgba(0, 0, 0, 0.18) : "transparent"
        Text {
            anchors.centerIn: parent
            text: "󰅂"; font.pixelSize: 16
            color: Services.Theme.textDim
        }
        MouseArea {
            id: menuMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { Services.Sounds.click(); root.menuRequested(); }
        }
    }
}
