import QtQuick
import Quickshell
import qs.services as Services
import qs.ui
// Charge en cours : un disque qui se remplit. value 0..1.
// La vague ne bouge que lorsque la valeur change (rien ne tourne au repos).
Item {
    id: root
    property real value: 0
    property color color: Services.Theme.popupAccent
    property string text: ""
    property string label: ""
    property int size: 128

    implicitWidth: size
    implicitHeight: size

    property real shown: Math.max(0, Math.min(1, value))
    Behavior on shown { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
    property real _last: -1
    onValueChanged: if (Math.abs(value - _last) > 0.01) { _last = value; wave.restart(); }

    ShaderEffect {
        id: drop
        anchors.fill: parent
        property real level: root.shown
        property real phase: 0
        property real size: width
        property color fill: root.color
        property color back: Services.Theme.bgAlt
        blending: true
        fragmentShader: "file://" + Quickshell.shellPath("shaders/liquid.frag.qsb")
        NumberAnimation on phase {
            id: wave
            running: false
            from: 0; to: 2 * Math.PI
            duration: 1100
            easing.type: Easing.OutSine
        }
    }

    Column {
        anchors.centerIn: parent
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.text
            color: Services.Theme.text
            font.pixelSize: Math.round(root.size * 0.23)
            font.weight: Font.Bold
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.label
            color: Services.Theme.text
            font.pixelSize: 11
            font.weight: Font.Bold
        }
    }
}
