import QtQuick
import qs.services as Services
import qs.ui
// étiquette (source, état…) : texte coloré, sans fond
Item {
    property string label: ""
    property color tone: Services.Theme.accent
    implicitWidth: tagText.implicitWidth + 4; implicitHeight: 18
    Text {
        id: tagText
        anchors.centerIn: parent
        text: parent.label
        color: parent.tone; font.pixelSize: 11; font.weight: Font.Bold
    }
}
