import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
// Indicateur de confidentialité (style GNOME / Caelestia) : pastille
// orange quand une application enregistre le micro, rouge quand l'écran
// est partagé / capturé ou que la webcam est utilisée. Clic = couper /
// rétablir le micro. Invisible le reste du temps. Données natives
// Pipewire (types de nœuds), aucun polling.
Components.Pill {
    id: root

    readonly property var micApps: Services.Privacy.micApps
    readonly property bool mic: Services.Privacy.mic
    readonly property bool screen: Services.Privacy.screen
    readonly property bool camera: Services.Privacy.camera
    readonly property bool shown: mic || screen || camera
    onClicked: if (mic) Services.Audio.toggleMicMute()

    tint: screen || camera ? Services.Theme.danger : Services.Theme.warning
    visible: implicitWidth > 1
    implicitWidth: shown ? row.implicitWidth + 18 : 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 200 } }
    clip: true

    tip: shown ? ({
        title: "Confidentialité",
        rows: (mic ? [["Micro", [...new Set(micApps)].join(", ")]] : [])
            .concat(screen ? [["Écran", "partagé / enregistré"]] : [])
            .concat(camera ? [["Webcam", "utilisée"]] : [])
            .concat(mic ? [["Clic", Services.Audio.micMuted ? "rétablir le micro" : "couper le micro"]] : [])
    }) : null

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5
        Text {
            visible: root.mic
            anchors.verticalCenter: parent.verticalCenter
            text: Services.Audio.micMuted ? "󰍭" : "󰍬"
            color: Services.Audio.micMuted ? Services.Theme.textDim : Services.Theme.warning
            font.pixelSize: 14
        }
        Text {
            visible: root.screen
            anchors.verticalCenter: parent.verticalCenter
            text: "󰹑"
            color: Services.Theme.danger
            font.pixelSize: 14
        }
        Text {
            visible: root.camera
            anchors.verticalCenter: parent.verticalCenter
            text: "󰕧"
            color: Services.Theme.danger
            font.pixelSize: 14
        }
    }

    // pulsation discrète à l'apparition (ou quand une nouvelle source
    // s'ajoute), puis pastille fixe. PERF : en boucle infinie, une appli
    // qui garde le micro ouvert en permanence (dictée vocale…) faisait
    // redessiner la barre 60 fois/s sans fin.
    SequentialAnimation {
        id: pulseAnim
        loops: 3
        onStopped: row.opacity = 1
        NumberAnimation { target: row; property: "opacity"; to: 0.5; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { target: row; property: "opacity"; to: 1.0; duration: 900; easing.type: Easing.InOutSine }
    }
    function _kick() { if (root.shown) pulseAnim.restart(); else { pulseAnim.stop(); row.opacity = 1; } }
    onShownChanged: _kick()
    onMicChanged: _kick()
    onScreenChanged: _kick()
    onCameraChanged: _kick()
    Component.onCompleted: _kick()
}
