import QtQuick
import qs.services as Services
// Curseur plat réutilisable : une goutte qui pousse la matière, molette.
Item {
    id: root

    property real value: 0          // 0..1
    property color tint: Services.Theme.popupAccent
    property real step: 0.03        // pas de la molette
    readonly property bool pressed: area.pressed
    signal moved(real v)

    implicitHeight: 20
    activeFocusOnTab: true
    Keys.onLeftPressed: moved(clamp(value - step))
    Keys.onRightPressed: moved(clamp(value + step))

    function clamp(v) { return Math.max(0, Math.min(1, v)); }

    readonly property real _pos: 9 + (width - 18) * clamp(value)
    property real _shownPos: _pos
    Behavior on _shownPos {
        enabled: !area.pressed
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width; height: 8; radius: 4
        color: Services.Theme.bgAlt
        border.width: root.activeFocus ? 1 : 0
        border.color: Services.Theme.text
    }
    Goo {
        anchors.fill: parent
        k: 16
        gloss: 0
        fill: root.tint
        glow: "white"
        radii: Qt.vector4d(4, 10, 0, 0)
        b0: Qt.vector4d(root._shownPos / 2, height / 2, root._shownPos / 2, 4)
        b3: Qt.vector4d(root._shownPos, height / 2, area.pressed ? 9.5 : 8.5, area.pressed ? 9.5 : 8.5)
    }
    MouseArea {
        id: area
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onPressed: (m) => root.moved(root.clamp(m.x / width))
        onPositionChanged: (m) => { if (pressed) root.moved(root.clamp(m.x / width)); }
        property real acc: 0
        onWheel: (w) => {
            acc += w.angleDelta.y;
            if (Math.abs(acc) < 120) return;
            const dir = acc > 0 ? 1 : -1;
            acc = 0;
            root.moved(root.clamp(root.value + dir * root.step));
        }
    }
}
