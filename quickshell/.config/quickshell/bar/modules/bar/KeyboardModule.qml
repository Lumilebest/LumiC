import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.components as Components
import qs.services as Services
import qs.ui
// Disposition clavier (FR / US…) + témoin Verr. Maj.
//  - disposition : lue une fois au démarrage (hyprctl devices -j, clavier
//    "main"), puis mise à jour par l'événement Hyprland "activelayout"
//    (data = "clavier,Nom de la disposition") : aucun polling.
//  - Verr. Maj : LED sysfs de chaque clavier, relues toutes les 400 ms (lecture
//    d'un octet, pas de processus lancé) ; le témoin ne prend aucune place
//    quand il est éteint.
//  - masqué entièrement s'il n'y a qu'une seule disposition et Maj éteint.
// Clic = disposition suivante (comme Ctrl+Alt+Maj).
Components.Pill {
    id: root

    property string layoutName: ""
    property int layoutCount: 1
    property var capsLeds: []   // une LED par clavier (interne, sans fil…)
    readonly property bool caps: leds.instances.some(l => l.on)

    // "French" -> FR ; "English (US)" -> US ; "German (Neo 2)" -> DE…
    readonly property var known: ({ "french": "FR", "english": "EN", "german": "DE", "spanish": "ES",
                                    "italian": "IT", "russian": "RU", "portuguese": "PT", "arabic": "AR" })
    function shortName(n) {
        const paren = n.match(/\(([A-Z]{2,3})\)/);
        if (paren) return paren[1];
        const first = n.split(/[ (]/)[0].toLowerCase();
        return root.known[first] ?? n.slice(0, 2).toUpperCase();
    }
    readonly property string code: layoutName ? shortName(layoutName) : "??"
    readonly property bool shown: layoutCount > 1 || caps

    visible: implicitWidth > 1
    implicitWidth: shown ? row.implicitWidth + 18 : 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    clip: true
    tint: caps ? Services.Theme.warning : hue

    onClicked: switcher.startDetached()

    tip: ({
        title: "Clavier",
        rows: [["Disposition", root.layoutName || "?"], ["Verr. Maj", root.caps ? "activé" : "désactivé"], ["Clic", "disposition suivante"]]
    })

    Process {
        id: switcher
        command: ["hyprctl", "switchxkblayout", "all", "next"]
    }

    // lecture initiale : disposition du clavier principal
    Process {
        id: init
        running: true
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const kbs = JSON.parse(this.text).keyboards ?? [];
                    const kb = kbs.find(k => k.main) ?? kbs[0];
                    if (kb) {
                        root.layoutName = kb.active_keymap ?? "";
                        root.layoutCount = (kb.layout ?? "").split(",").filter(x => x).length || 1;
                    }
                } catch (e) {}
            }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name === "activelayout") {
                const i = ev.data.indexOf(",");
                const name = ev.data.slice(i + 1);
                if (name && name !== "error") root.layoutName = name;
                rescan.restart();   // aussi émis quand un clavier est branché
            } else if (ev.name === "configreloaded") {
                init.running = true;
                rescan.restart();
            }
        }
    }

    // LED présentes : relues quand un clavier est branché ou débranché (le
    // numéro inputN change à chaque branchement)
    Process {
        id: ledScan
        running: true
        command: ["sh", "-c", "ls -d /sys/class/leds/*::capslock 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: root.capsLeds = this.text.split("\n").filter(l => l)
        }
    }
    Timer { id: rescan; interval: 1000; onTriggered: ledScan.running = true }

    Variants {
        id: leds
        model: root.capsLeds
        FileView {
            required property string modelData
            property bool on: false
            path: modelData + "/brightness"
            blockLoading: true
            printErrors: false
            onLoaded: on = parseInt(text()) > 0
            onLoadFailed: { on = false; if (!rescan.running) rescan.start(); }
        }
    }
    Timer {
        interval: 400
        repeat: true
        running: root.capsLeds.length > 0
        onTriggered: leds.instances.forEach(l => l.reload())
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            visible: root.caps
            text: "󰪛"
            color: Services.Theme.warning
            font.pixelSize: 14
            anchors.verticalCenter: parent.verticalCenter
        }
        Components.BarBadge {
            visible: root.layoutCount > 1
            text: root.code
            tone: Services.Theme.text
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
