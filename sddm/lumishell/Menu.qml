import QtQuick
import "."

// Menu déroulant (session, clavier, utilisateur). Un seul exemplaire,
// rempli à l'ouverture ; flèches + Entrée ou souris, Échap pour fermer.
Item {
    id: root
    anchors.fill: parent
    visible: false

    property string title: ""
    property var entries: []      // [texte, …]
    property int current: -1      // choix en vigueur
    property int cursor: 0        // ligne visée au clavier
    property Item anchorItem: null
    property var onPick: null
    property real above: 0        // bords de l'ancre, marge comprise
    property real below: 0
    signal closed()

    function open(anchor, name, list, index, pick) {
        title = name; entries = list; current = index; cursor = Math.max(0, index);
        onPick = pick; anchorItem = anchor;
        const p = anchor.mapToItem(root, 0, 0);
        card.x = Math.max(6, Math.min(root.width - card.width - 6, p.x + anchor.width / 2 - card.width / 2));
        above = p.y - 12;
        below = p.y + anchor.height + 12;
        visible = true;
        forceActiveFocus();
    }
    function close() { if (visible) { visible = false; anchorItem = null; closed(); } }
    function pick(i) { const f = onPick; if (f && i >= 0 && i < entries.length) f(i); close(); }

    Keys.onPressed: e => {
        e.accepted = true;
        if (e.key === Qt.Key_Escape) close();
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) cursor = (cursor + entries.length - 1) % entries.length;
        else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) cursor = (cursor + 1) % entries.length;
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) pick(cursor);
    }

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    Rectangle {
        id: card
        width: 280
        // liaison et non calcul à l'ouverture : la hauteur n'est connue qu'après
        y: root.below + height <= root.height - 6 ? root.below : Math.max(6, root.above - height)
        height: col.implicitHeight + 24
        radius: Theme.radius
        color: Theme.alpha(Theme.bg, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.10)
        MouseArea { anchors.fill: parent }

        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 4
            Label {
                text: root.title
                leftPadding: 6
                bottomPadding: 6
                font.pixelSize: 14
                font.weight: Font.Bold
            }
            Repeater {
                model: root.entries
                Rectangle {
                    id: line
                    required property int index
                    required property string modelData
                    readonly property bool chosen: index === root.current
                    width: col.width
                    height: 38
                    radius: 10
                    color: chosen ? Theme.alpha(Theme.accent, 0.18)
                         : index === root.cursor ? Theme.surface : "transparent"
                    border.width: index === root.cursor && chosen ? 1 : 0
                    border.color: Theme.accent
                    Label {
                        anchors { left: parent.left; right: mark.left; leftMargin: 12; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: line.modelData
                        elide: Text.ElideRight
                        font.pixelSize: 13
                        color: line.chosen ? Theme.accent : Theme.text
                    }
                    Label {
                        id: mark
                        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        text: line.chosen ? "󰄬" : ""
                        color: Theme.accent
                        font.pixelSize: 14
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.cursor = line.index
                        onClicked: root.pick(line.index)
                    }
                }
            }
        }
    }
}
