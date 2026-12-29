import QtQuick
import qs.services as Services
import qs.ui
// Icône de menu, nue : pas de pastille derrière. La couleur ne sert qu'à
// signaler un état (alerte, actif), jamais à décorer.

Item {
    id: root
    property string icon: ""
    property color color: Services.Theme.textDim
    property int size: 36

    implicitWidth: Math.round(size * 0.7)
    implicitHeight: size

    Text {
        anchors.centerIn: parent
        text: root.icon
        font.pixelSize: Math.round(root.size * 0.56)
        color: root.color
    }
}
