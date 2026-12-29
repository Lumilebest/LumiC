import QtQuick
import qs.ui

// Fait défiler un texte s'il dépasse la largeur disponible.
// fadeColor DOIT correspondre au fond réel derrière le texte.

Item {
    id: root

    property string text: ""
    property color textColor: "white"
    property color fadeColor: "black"
    property int pixelSize: 13
    property int fontWeight: Font.Normal

    implicitHeight: label.implicitHeight
    clip: true

    readonly property bool overflowing: label.implicitWidth > width

    Text {
        id: label
        text: root.text
        color: root.textColor
        font.pixelSize: root.pixelSize
        font.weight: root.fontWeight
        x: 0

        // PERF : plus de boucle infinie. Un défilement continu forçait la
        // barre à se redessiner ~60 fois/s tant qu'un titre était long.
        // Le texte défile 1 aller-retour quand il change, puis se fige
        // au début ; survoler le texte relance le défilement.
        // Durée = distance qui DÉPASSE à 50 px/s (avant : largeur totale
        // à ~33 px/s, 2 allers-retours -> ~75 s à 60 i/s pour un long titre
        // YouTube, mesuré 10/12 : +5 % CPU qs, +8 % CPU Hyprland).
        readonly property real overflowPx: Math.max(0, label.implicitWidth - root.width + 20)
        readonly property int scrollMs: Math.max(1500, overflowPx * 20)
        SequentialAnimation {
            id: scroll
            loops: 1
            onStopped: label.x = 0

            NumberAnimation {
                target: label
                property: "x"
                from: 0
                to: -label.overflowPx
                duration: label.scrollMs
                easing.type: Easing.InOutSine
            }
            PauseAnimation { duration: 600 }
            NumberAnimation {
                target: label
                property: "x"
                to: 0
                duration: label.scrollMs
                easing.type: Easing.InOutSine
            }
            PauseAnimation { duration: 600 }
        }
    }

    function _kick() {
        if (root.overflowing && root.visible) scroll.restart();
        else { scroll.stop(); label.x = 0; }
    }
    onTextChanged: Qt.callLater(_kick)
    onOverflowingChanged: Qt.callLater(_kick)
    onVisibleChanged: Qt.callLater(_kick)
    Component.onCompleted: Qt.callLater(_kick)
    HoverHandler {
        onHoveredChanged: if (hovered && root.overflowing && !scroll.running) scroll.restart()
    }

    // fondu aux bords pour masquer la coupe du défilement
    Rectangle {
        visible: root.overflowing && label.x < 0   // au repos, la première lettre reste nette
        anchors.left: parent.left
        width: 12; height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: root.fadeColor }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Rectangle {
        visible: root.overflowing
        anchors.right: parent.right
        width: 12; height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: root.fadeColor }
        }
    }
}
