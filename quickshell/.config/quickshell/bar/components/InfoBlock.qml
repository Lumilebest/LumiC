import QtQuick
import qs.services as Services
import qs.ui
// Détail précis d'une info : bloc compact (petit libellé + petite valeur
// en gras), à ranger dans une Grid sous la valeur principale (BigValue).

GlassTile {
    id: root
    property string icon: ""
    property string label: ""
    property string value: ""
    property color iconColor: Services.Theme.popupAccent
    property color valueColor: Services.Theme.text

    implicitWidth: 100
    implicitHeight: col.implicitHeight + 20
    radius: Services.Theme.radiusS

    Column {
        id: col
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 12
        spacing: 2

        Text {
            text: root.label
            color: Services.Theme.textDim
            font.pixelSize: 11
            font.weight: Font.Bold
            elide: Text.ElideRight
            width: parent.width
        }
        Text {
            text: root.value
            color: root.valueColor
            font.pixelSize: 14
            font.weight: Font.Bold
            elide: Text.ElideRight
            width: parent.width
            Behavior on color { ColorAnimation { duration: 180 } }
        }
    }
}
