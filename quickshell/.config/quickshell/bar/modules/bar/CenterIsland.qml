import QtQuick
import qs.components as Components
Components.Island {
    id: root
    implicitWidth: row.implicitWidth + 16

    // un seul bouton : l'horloge, qui accueille aussi la lecture en cours
    Components.ModuleRow {
        id: row
        modules: ["ClockModule"]
        anchors.centerIn: parent
    }
}
