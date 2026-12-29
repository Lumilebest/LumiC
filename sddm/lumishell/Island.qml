import QtQuick
import "."

// Îlot de la barre : mêmes cotes que components/Island.qml.
Rectangle {
    default property alias content: row.data
    implicitWidth: row.implicitWidth + 16
    implicitHeight: 40
    radius: 14
    color: Theme.alpha(Theme.bg, 0.86)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.06)

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 2
    }
}
