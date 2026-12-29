import QtQuick
import qs.services as Services
// Filet vertical discret entre deux groupes de modules dans un îlot.
Item {
    width: 9
    height: 16
    anchors.verticalCenter: parent.verticalCenter
    Rectangle {
        anchors.centerIn: parent
        width: 1; height: parent.height
        color: Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, 0.10)
    }
}
