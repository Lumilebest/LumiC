import QtQuick
import qs.components as Components
import qs.services as Services
import qs.modules.panels
import qs.ui
Components.Pill {
    id: root
    hue: Services.Theme.pink
    implicitWidth: row.implicitWidth + 14
    active: Services.PopupManager.isOpenFor(root)
    onClicked: Services.PopupManager.toggleFor(root, soundPanelComponent, Services.Theme.menuM, Services.MediaX.artUrl, true)

    // clic milieu : couper / rétablir le son
    onMiddleClicked: Services.Audio.toggleMute()

    // molette sur l'icône bar : ajustement rapide sans ouvrir le popup
    // (même pattern que BrightnessModule, pour une barre cohérente)
    onWheelStep: (dir) => Services.Audio.setVolume(Services.Audio.volume + dir * 0.05)

    readonly property Component soundPanelComponent: Services.Parts.panel("SoundPanel")

    tip: ({
        title: Services.Audio.sink?.description || Services.Audio.sink?.nickname || "Sortie audio",
        rows: [
            ["Volume", Services.Audio.muted ? "muet (" + Math.round(Services.Audio.volume * 100) + " %)" : Math.round(Services.Audio.volume * 100) + " %"],
            ["Micro", Services.Audio.micMuted ? "coupé" : Math.round(Services.Audio.micVolume * 100) + " %"]
        ].concat(Services.MediaX.title ? [["Lecture", (Services.MediaX.playing ? "󰐊 " : "󰏤 ") + Services.MediaX.title + (Services.MediaX.artist ? " — " + Services.MediaX.artist : "")]] : [])
         .concat([["Molette / clic milieu", "volume / muet"]])
    })

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Components.BarRing {
            anchors.verticalCenter: parent.verticalCenter
            icon: Services.Audio.muted ? "󰝟" : Services.Audio.volume >= 0.66 ? "󰕾" : Services.Audio.volume >= 0.33 ? "󰖀" : Services.Audio.volume > 0 ? "󰕿" : "󰝟"
            value: Services.Audio.muted ? 0 : Services.Audio.volume
            iconColor: Services.Audio.muted ? Services.Theme.textDim : root.iconColor
        }
        Text {
            visible: Services.Store.barPercent
            anchors.verticalCenter: parent.verticalCenter
            text: Services.Audio.muted ? "Muet" : Math.round(Services.Audio.volume * 100)
            color: Services.Audio.muted ? Services.Theme.textDim : Services.Theme.text
            font.pixelSize: 13; font.weight: Font.Bold
        }
    }
}
