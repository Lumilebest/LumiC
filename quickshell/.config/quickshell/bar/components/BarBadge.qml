import QtQuick
import qs.services as Services
import qs.ui
// Compteur de la barre : petit nombre (ou code) dans une pastille teintée.
Rectangle {
    id: root
    property string text: ""
    property color tone: Services.Theme.accent
    property color textColor: tone
    width: Math.max(height, label.implicitWidth + 10)
    height: 18; radius: 9
    color: Qt.rgba(tone.r, tone.g, tone.b, 0.18)
    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.textColor
        font.pixelSize: 11; font.weight: Font.Bold
    }
}
