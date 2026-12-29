pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Luminosité de l'écran via brightnessctl. Service séparé (au lieu de
// vivre dans BrightnessModule.qml) car le contenu du popup est chargé
// par SharedPopup.qml dans un contexte QML distinct du Pill de la
// bar — un état local au module ne serait plus accessible une fois le
// contenu affiché ailleurs.

Singleton {
    id: root

    property real level: 0.7
    property string state: ""   // "ok" | "missing" (brightnessctl absent) | "nodevice" | "denied" (droits)

    readonly property bool available: state === "ok" || state === "denied"
    property string _dev: ""
    signal userChanged()   // molette, menu ou touches : pas hypridle ni la relecture de fond
    property bool _fromKeys: false
    property int _max: 0

    // Une seule détection par brightnessctl ; ensuite la valeur est relue
    // directement dans sysfs, sans lancer de processus. `-c backlight` :
    // sans lui, brightnessctl se rabat sur une LED de clavier quand le PC
    // n'a pas d'écran réglable.
    Process {
        id: readProc
        running: true
        command: ["sh", "-c", "if ! command -v brightnessctl >/dev/null 2>&1; then echo MISSING; else brightnessctl -c backlight -m 2>/dev/null | head -1; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = this.text.trim();
                if (t === "MISSING") { root.state = "missing"; return; }
                const f = t.split(",");   // appareil,classe,valeur,pourcent,max
                const max = parseInt(f[4]);
                if (!(max > 0)) { root.state = "nodevice"; return; }
                root._max = max;
                root._dev = f[0];
                root.level = parseInt(f[2]) / max;
                if (root.state !== "denied") root.state = "ok";
            }
        }
    }
    FileView {
        id: sysfs
        path: root._dev ? "/sys/class/backlight/" + root._dev + "/brightness" : ""
        printErrors: false
        onLoaded: {
            if (setProc.running || root._pending) return;   // réglage en cours : notre valeur fait foi
            const v = parseInt(text()) / root._max;
            if (!isNaN(v) && Math.abs(v - root.level) > 0.004) root.level = v;
            if (root._fromKeys) { root._fromKeys = false; root.userChanged(); }
        }
    }

    function refresh() { if (root._dev) sysfs.reload(); else readProc.running = true; }

    // rafraîchit après un changement au clavier (bind Hyprland -> qs ipc)
    IpcHandler {
        target: "brightness"
        function refresh(): void { root._fromKeys = root._dev !== ""; root.refresh(); }
    }
    // filet de sécurité : changements externes (autre outil, auto-luminosité)
    Timer {
        interval: 5000
        running: root._dev !== ""
        repeat: true
        onTriggered: root.refresh()
    }

    // Molette rapide : un réglage demandé pendant que le précédent s'applique
    // est mémorisé et lancé juste après, au lieu d'être perdu.
    property bool _pending: false
    function setBrightness(v) {
        // garde-fou : jamais en dessous de 2%, un écran à 0% noir total
        // est difficile à récupérer visuellement sans repère
        root.level = Math.max(0.02, Math.min(1, v));
        root.userChanged();
        if (setProc.running) root._pending = true;
        else root._apply();
    }
    function _apply() {
        root._pending = false;
        setProc.command = ["brightnessctl", "-c", "backlight", "set", Math.round(root.level * 100) + "%"];
        setProc.running = true;
    }
    Process {
        id: setProc
        command: []
        onExited: (code) => {
            if (code === 0) root.state = "ok";
            else if (root._dev) root.state = "denied";   // sans écran réglable, l'échec ne vient pas des droits
            if (root._pending) Qt.callLater(root._apply);
        }
    }
}
