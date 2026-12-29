pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Qui utilise le micro / capture l'écran, d'après les nœuds Pipewire
// (aucun polling). Partagé par PrivacyModule (indicateur) et
// NotificationsX (silence automatique pendant un partage d'écran).
Singleton {
    id: root

    // applis qui capturent de l'audio pour elles-mêmes (visualiseur, vu-mètres)
    readonly property var ignored: ["cava", "pavucontrol", "pwvucontrol", "quickshell", "qs"]

    function appOf(n) {
        const p = n.properties ?? {};
        return (p["application.name"] || p["application.process.binary"] || n.name || "").toString();
    }
    function has(n, flag) { return (n.type & flag) === flag; }

    readonly property var micApps: Pipewire.ready ? Pipewire.nodes.values
        .filter(n => root.has(n, PwNodeType.AudioInStream))
        .filter(n => {
            const p = n.properties ?? {};
            if ((p["stream.capture.sink"] ?? "") === "true") return false; // écoute d'une sortie, pas d'un micro
            const a = root.appOf(n).toLowerCase();
            return !root.ignored.some(i => a === i || a.startsWith(i + " "));
        })
        .map(root.appOf) : []

    readonly property var screenNodes: Pipewire.ready ? Pipewire.nodes.values
        .filter(n => root.has(n, PwNodeType.VideoSource)
                     && /xdg-desktop-portal|screencast/i.test((n.name ?? "") + " " + ((n.properties ?? {})["media.name"] ?? ""))) : []

    // Webcam : compteur d'utilisation du pilote USB, > 0 dès qu'une appli
    // l'ouvre (Pipewire ne voit pas les accès directs). Lecture d'un octet.
    property bool camera: false
    FileView {
        id: uvc
        path: "/sys/module/uvcvideo/refcnt"
        printErrors: false
        onLoaded: root.camera = parseInt(text()) > 0
        onLoadFailed: root.camera = false
    }
    Timer { interval: 2000; repeat: true; running: true; onTriggered: uvc.reload() }

    readonly property bool mic: micApps.length > 0
    readonly property bool screen: screenNodes.length > 0

    // les propriétés des nœuds ne sont fiables qu'une fois suivis
    PwObjectTracker {
        objects: Pipewire.ready ? Pipewire.nodes.values.filter(n => n.isStream || root.has(n, PwNodeType.VideoSource)) : []
    }
}
