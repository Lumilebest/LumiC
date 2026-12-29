import QtQuick
import qs.services as Services
import qs.ui
// état vide : grande icône + deux lignes
Column {
    property string icon: ""
    property string title: ""
    property string text: ""
    property color tone: Services.Theme.textDim
    spacing: 4
    topPadding: 14; bottomPadding: 14
    Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.icon; font.pixelSize: 28; color: parent.tone }
    Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.title; font.pixelSize: 14; font.weight: Font.Bold; color: Services.Theme.text }
    Text {
        visible: text !== ""
        width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
        text: parent.text; font.pixelSize: 11; color: Services.Theme.textDim
    }
}
