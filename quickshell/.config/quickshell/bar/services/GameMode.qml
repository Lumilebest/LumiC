pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Deux choses distinctes :
//  1. clients : nombre de jeux lancés sous Feral GameMode (gamemoderun /
//     Steam). Lu sur D-Bus ; mis à jour par `gdbus monitor` (événements,
//     pas de polling).
//  2. perfMode : « mode jeu » Hyprland, coupe animations, flou, ombres,
//     arrondis et gaps (idée de Caelestia). Les valeurs d'origine sont
//     lues juste avant (hyprctl getoption -j) et gardées dans Store pour
//     être restaurées à l'identique, même après un redémarrage du shell.
//     Config Hyprland en Lua : `hyprctl keyword` n'existe plus, on passe
//     par une fonction Lua envoyée à `hyprctl dispatch`.
Singleton {
    id: root

    property int clients: 0
    readonly property bool gameRunning: clients > 0
    readonly property bool perfMode: Object.keys(Store.gameModeSaved ?? {}).length > 0

    // --- GameMode (D-Bus) ---
    Process {
        id: query
        command: ["busctl", "--user", "get-property", "com.feralinteractive.GameMode",
                  "/com/feralinteractive/GameMode", "com.feralinteractive.GameMode", "ClientCount"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = this.text.match(/^i\s+(\d+)/);
                root.clients = m ? parseInt(m[1]) : 0;
            }
        }
    }
    Process {
        id: monitor
        running: true
        command: ["gdbus", "monitor", "--session", "--dest", "com.feralinteractive.GameMode"]
        stdout: SplitParser {
            onRead: (line) => {
                // gamemoded arrêté ou planté : plus aucun jeu suivi. Pas de
                // relecture, busctl relancerait le service.
                if (line.includes("does not have an owner")) { refresh.stop(); root.clients = 0; return; }
                if (line.includes("ClientCount") || line.includes("owned by")) refresh.restart();
            }
        }
        onRunningChanged: if (!running) retry.start() // gdbus absent (pas de signal exited) / session D-Bus relancée
    }
    Timer { id: refresh; interval: 150; onTriggered: query.running = true }
    Timer { id: retry; interval: 30000; onTriggered: monitor.running = true }
    Component.onCompleted: { query.running = true; Qt.callLater(root._dropStale); }

    // --- Mode performance Hyprland ---
    // Une nouvelle session Hyprland repart de sa config normale : un mode jeu
    // enregistré dans la précédente n'est plus appliqué, on l'oublie.
    readonly property string session: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? ""
    function _dropStale() {
        if (Store.ready && perfMode && Store.gameModeSession !== session) Store.gameModeSaved = {};
    }
    Connections {
        target: Store
        function onReadyChanged() { Qt.callLater(root._dropStale); }
    }
    readonly property var options: ["animations:enabled", "decoration:blur:enabled", "decoration:shadow:enabled",
                                    "decoration:rounding", "general:gaps_in", "general:gaps_out", "general:border_size"]

    Process {
        id: snapshot
        command: ["sh", "-c", root.options.map(o => "hyprctl getoption " + o + " -j").join("; echo; ")]
        stdout: StdioCollector {
            onStreamFinished: {
                const saved = {};
                for (const chunk of this.text.split(/\n\s*\n/)) {
                    try {
                        const o = JSON.parse(chunk);
                        saved[o.option] = o.bool ?? o.int ?? o.float ?? parseInt(String(o.css ?? "0").split(" ")[0]);
                    } catch (e) {}
                }
                if (Object.keys(saved).length === 0) return;
                Store.gameModeSession = root.session;
                Store.gameModeSaved = saved;
                root.apply({ "animations:enabled": false, "decoration:blur:enabled": false,
                             "decoration:shadow:enabled": false, "decoration:rounding": 0,
                             "general:gaps_in": 0, "general:gaps_out": 0, "general:border_size": 1 });
            }
        }
    }

    // { "a:b:c": v } -> hl.config({ a = { b = { c = v } } })
    function luaTable(values) {
        const tree = {};
        for (const k in values) {
            const parts = k.split(":");
            let node = tree;
            for (let i = 0; i < parts.length - 1; i++) node = node[parts[i]] = node[parts[i]] ?? {};
            node[parts[parts.length - 1]] = values[k];
        }
        const ser = v => typeof v === "object"
            ? "{ " + Object.keys(v).map(k => k + " = " + ser(v[k])).join(", ") + " }"
            : String(v);
        return ser(tree);
    }
    function apply(values) {
        Hyprland.dispatch("function() hl.config(" + luaTable(values) + ") end");
    }

    function enable() { if (!perfMode) snapshot.running = true; }
    function disable() {
        if (!perfMode) return;
        apply(Store.gameModeSaved);
        Store.gameModeSaved = {};
    }
    function toggle() { perfMode ? disable() : enable(); }
}
