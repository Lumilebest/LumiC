import QtQuick
import qs.components as Components
Components.Island {
    id: root
    implicitWidth: row.implicitWidth + 16

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        spacing: 8

        // --- Micro / écran en cours d'utilisation (invisible sinon) ---
        Components.ModuleRow {
            anchors.verticalCenter: parent.verticalCenter
            modules: ["PrivacyModule", "GameModule"]
        }

        // --- Groupe connectivité ---
        Components.ModuleRow {
            anchors.verticalCenter: parent.verticalCenter
            modules: ["KeyboardModule", "WifiModule", "BluetoothModule"]
        }

        Components.Separator {}

        // --- Groupe média / énergie ---
        Components.ModuleRow {
            anchors.verticalCenter: parent.verticalCenter
            modules: ["BrightnessModule", "SoundModule", "BatteryModule"]
        }

        Components.Separator {}

        // --- Groupe actions / système ---
        Components.ModuleRow {
            anchors.verticalCenter: parent.verticalCenter
            modules: ["SettingsModule", "ClipboardModule", "PowerModule"]
        }
    }
}
