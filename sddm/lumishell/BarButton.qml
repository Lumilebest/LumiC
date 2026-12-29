import QtQuick
import "."

// Tuile de la barre : transparente au repos, voile au survol, accent si active.
// confirmLabel non vide : le premier clic demande confirmation pendant 3 s.
Rectangle {
    id: root

    property string icon: ""
    property string label: ""
    property string confirmLabel: ""
    property int textSize: 0              // 0 = tailles de la barre (icône 14, texte 12)
    property color idleColor: Theme.text
    property bool active: false
    property bool armed: false
    signal activated()

    function press() {
        if (confirmLabel !== "" && !armed) { armed = true; disarm.restart(); return; }
        armed = false;
        activated();
    }
    onActiveFocusChanged: if (!activeFocus) armed = false

    readonly property color tone: armed ? Theme.danger : active ? Theme.accent : Theme.text
    readonly property string shownLabel: armed ? confirmLabel : label

    implicitWidth: Math.max(30, row.implicitWidth + 16)
    implicitHeight: 30
    radius: 10
    color: Theme.alpha(tone, armed || active ? 0.18 : area.pressed ? 0.12 : area.containsMouse ? 0.07 : 0)
    border.width: activeFocus ? 2 : 0
    border.color: Theme.accent

    activeFocusOnTab: true
    Keys.onSpacePressed: press()
    Keys.onReturnPressed: press()
    Keys.onEnterPressed: press()

    Behavior on color { enabled: Theme.animations; ColorAnimation { duration: 140 } }
    Behavior on implicitWidth { enabled: Theme.animations; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    Timer { id: disarm; interval: 3000; onTriggered: root.armed = false }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7
        Label {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.icon !== ""
            text: root.icon
            font.pixelSize: root.textSize || 14
            color: root.armed || root.active ? root.tone : root.idleColor
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.shownLabel !== ""
            text: root.shownLabel
            font.pixelSize: root.textSize || 12
            font.weight: Font.DemiBold
            color: root.armed || root.active ? root.tone : root.idleColor
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.press()
    }
}
