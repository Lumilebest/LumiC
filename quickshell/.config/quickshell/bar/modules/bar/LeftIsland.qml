import QtQuick
import qs.components as Components
Components.Island {
    id: root
    implicitWidth: row.implicitWidth + 16
    // L'îlot anime sa largeur *après* celle des modules (sa Behavior suit
    // une largeur déjà animée) : il est donc en retard quand un module
    // s'élargit (dépliage du tray). On masque ce qui dépasse du fond.
    // Les popups et info-bulles vivent ailleurs (shell.qml), pas coupés.
    contentArea.clip: true

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        spacing: 8

        // --- Identité + bureau ---
        WorkspaceModule {}

        Components.Separator {}

        // --- Système (CPU / GPU / RAM / disque regroupés, détails dans le menu) ---
        SystemModule {}

        Components.Separator {}

        // --- Groupe système ---
        Row {
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            SystemdModule {}
            UpdatesModule {}
            TrayModule {}
        }
    }
}
