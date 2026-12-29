import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
// Badge « jeu » : visible quand un jeu tourne sous Feral GameMode ou
// quand le mode jeu Hyprland est actif ; caché le reste du temps.
//   clic = activer / couper le mode jeu (animations, flou, ombres,
//          arrondis et gaps coupés, restaurés à l'identique ensuite)
//   clic milieu = silence auto des notifications on/off
Components.Pill {
    id: root

    readonly property var gm: Services.GameMode
    readonly property bool shown: gm.gameRunning || gm.perfMode

    hue: Services.Theme.success
    active: gm.perfMode
    visible: implicitWidth > 1
    implicitWidth: shown ? row.implicitWidth + 18 : 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 200 } }
    clip: true

    onClicked: gm.toggle()
    onMiddleClicked: Services.Store.autoQuiet = !Services.Store.autoQuiet

    tip: shown ? ({
        title: "Jeu",
        rows: [
            ["GameMode", gm.gameRunning ? gm.clients + (gm.clients > 1 ? " jeux actifs" : " jeu actif") : "inactif"],
            ["Mode jeu Hyprland", gm.perfMode ? "actif (effets coupés)" : "désactivé"],
            ["Silence auto", Services.Store.autoQuiet ? (Services.NotificationsX.autoQuiet ? "actif · " + Services.NotificationsX.autoQuietReason : "prêt") : "désactivé"],
            ["Clic / clic milieu", "mode jeu / silence auto"]
        ]
    }) : null

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5
        Text {
            text: "󰊴"
            color: root.gm.perfMode ? root.hue : Services.Theme.text
            font.pixelSize: 14
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            visible: root.gm.clients > 1
            text: root.gm.clients
            color: Services.Theme.text
            font.pixelSize: 12; font.weight: Font.Bold
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
