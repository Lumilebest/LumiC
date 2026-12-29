import QtQuick
import qs.services as Services
import qs.ui
// Valeur principale d'un menu : titre de l'info, grosse valeur (% ou
// autre unité), fine jauge dessous. Les détails plus précis viennent
// ensuite en petit (InfoBlock).

Column {
    id: root
    property real value: 0
    property color color: Services.Theme.popupAccent
    property string text: ""
    property string label: ""
    property bool showBar: true

    spacing: 2

    Text {
        text: root.label
        color: Services.Theme.textDim
        font.pixelSize: 13
        font.weight: Font.Bold
        width: parent.width
        elide: Text.ElideRight
    }
    Text {
        text: root.text
        color: Services.Theme.text
        font.pixelSize: 40
        font.weight: Font.Bold
        fontSizeMode: Text.Fit
        minimumPixelSize: 20
        width: parent.width
    }
    Item { visible: root.showBar; width: 1; height: 4 }
    Rectangle {
        visible: root.showBar
        width: parent.width; height: 7; radius: 3
        color: Services.Theme.surfaceHi
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, root.value))
            height: parent.height; radius: 3
            color: root.color
            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 200 } }
        }
    }
}
