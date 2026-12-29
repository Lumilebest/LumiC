pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Visualiseur audio factuel : lance cava une seule fois en sortie raw
// ASCII (pas de random), lit son flux stdout en continu via SplitParser
// (un flush = une frame de 28 valeurs 0-100 séparées par ';'). Ne tourne
// que si le popup Son est ouvert (bindé depuis SoundPanel) pour ne pas
// consommer de CPU en permanence.

Singleton {
    id: root

    property var levels: []            // [0..1, ...] 28 valeurs
    property bool active: false        // mis à true par SoundPanel quand visible
    property bool available: true      // passe à false si cava est absent ou s'arrête

    onActiveChanged: {
        if (active) {
            available = true;      // on retente à chaque ouverture (cava peut avoir été installé entre-temps)
            proc.running = true;
        } else {
            proc.running = false;
            levels = [];
        }
    }

    Process {
        id: proc
        command: ["cava", "-p", Quickshell.shellDir + "/config/cava.conf"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                const parts = line.split(";").filter(s => s.length > 0).map(Number);
                if (parts.length > 0) {
                    root.available = true;   // menu refermé puis rouvert aussitôt : l'arrêt de l'ancien cava l'avait mis à false
                    root.levels = parts.map(v => Math.max(0, Math.min(1, v / 100)));
                }
            }
        }
        // Un arrêt voulu (fermeture du menu) passe aussi par ici : seul un
        // arrêt PENDANT que le menu est ouvert compte. onRunningChanged et
        // non onExited, qui n'est pas émis si cava est absent.
        onRunningChanged: if (!running && root.active) root.available = false
    }
}
