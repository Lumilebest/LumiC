import QtQuick
import qs.services as Services
import qs.ui
// Bouton rond à icône, dans les menus (actualiser, couper le son…).
Rectangle {
    id: root
    property string icon: ""
    property string name: ""          // lu par les lecteurs d'écran
    property bool on: false
    property bool spinning: false
    property color tone: Services.Theme.popupAccent
    property int size: 36
    signal activated()

    width: size; height: size; radius: size / 2
    color: on ? tone : ma.containsMouse ? Services.Theme.surfaceHi : Services.Theme.surface
    Behavior on color { ColorAnimation { duration: 140 } }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: root.name
    Keys.onSpacePressed: activated()
    Keys.onReturnPressed: activated()
    border.width: activeFocus ? 2 : 0
    border.color: Services.Theme.text

    Text {
        anchors.centerIn: parent
        text: root.icon
        font.pixelSize: Math.round(root.size * 0.45)
        color: root.on ? Services.Theme.bg : root.spinning ? root.tone : Services.Theme.text
        RotationAnimator on rotation { running: root.spinning; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: Services.Sounds.hover()
        onClicked: { Services.Sounds.click(); root.activated(); }
    }
}
