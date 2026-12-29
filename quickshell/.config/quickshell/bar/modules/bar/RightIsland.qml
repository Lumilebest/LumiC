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
        Row {
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            PrivacyModule {}
            GameModule {}
        }

        // --- Groupe connectivité ---
        Row {
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            KeyboardModule {}
            WifiModule {}
            BluetoothModule {}
        }

        Components.Separator {}

        // --- Groupe média / énergie ---
        Row {
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            BrightnessModule {}
            SoundModule {}
            BatteryModule {}
        }

        Components.Separator {}

        // --- Groupe actions / système ---
        Row {
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            SettingsModule {}
            ClipboardModule {}
            PowerModule {}
        }
    }
}
