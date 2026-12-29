pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Historique du presse-papiers via cliphist. Suppose que
// `wl-paste --watch cliphist store` tourne déjà en arrière-plan (à
// démarrer une fois dans hyprland.lua, voir README) ; ce service ne
// fait que lire/sélectionner/supprimer les entrées existantes.

Singleton {
    id: root

    property var entries: []  // [{id, preview, fullLine}]
    property bool available: true

    function refresh() {
        listProc.running = true;
    }

    // Pas de polling continu : le module ClipboardModule appelle déjà
    // refresh() à l'ouverture du popup. cliphist ne change que si
    // l'utilisateur copie quelque chose pendant que le popup est ouvert,
    // donc pas besoin de vérifier en permanence en arrière-plan.

    Process {
        id: listProc
        property bool answered: false
        // cliphist absent : aucun signal hormis celui-ci
        onRunningChanged: {
            if (running) answered = false;
            else if (!answered) root.available = false;
        }
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                listProc.answered = true;
                const lines = this.text.split("\n").filter(l => l.length > 0);
                root.entries = lines.map(l => {
                    const tabIdx = l.indexOf("\t");
                    return {
                        id: l.substring(0, tabIdx),
                        preview: l.substring(tabIdx + 1),
                        fullLine: l
                    };
                });
                root.available = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: { if (this.text.length > 0) root.available = false; }
        }
    }

    // id vient de `cliphist list`, garanti numérique par cliphist —
    // validé strictement quand même avant toute interpolation shell
    // (défense en profondeur, coût négligeable).
    function copyEntry(id) {
        if (!/^\d+$/.test(String(id))) return;
        // id passé en argument positionnel ($1), jamais interpolé dans le script
        copyProc.command = ["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", String(id)];
        copyProc.running = true;
    }

    // `cliphist delete` attend la ligne COMPLÈTE ("<id>\t<preview>") sur
    // son entrée standard, pas juste l'ID en argument (sinon : "please
    // provide a delete query"). Écrite via stdin, jamais interpolée
    // dans une commande shell — aucun risque d'injection quel que soit
    // le contenu de la preview.
    function deleteEntry(fullLine) {
        // la miniature décodée part avec l'entrée (id passé en argument positionnel)
        const id = String(fullLine).split("\t")[0];
        deleteProc.command = ["sh", "-c", 'cliphist delete; [ -z "$1" ] || rm -f "$XDG_RUNTIME_DIR/lumishell-clip/$1"',
                              "sh", /^\d+$/.test(id) ? id : ""];
        deleteProc.stdinEnabled = true;
        deleteProc.running = true;
        deleteProc.write(fullLine + "\n");
        deleteProc.stdinEnabled = false;
    }

    // Miniatures : décodées une fois dans le dossier d'exécution (en RAM,
    // lisible par l'utilisateur seul). Écrit le chemin sur stdout.
    readonly property string thumbScript: 'umask 077; d="$XDG_RUNTIME_DIR/lumishell-clip"; mkdir -p "$d"; f="$d/$1"; ' +
        '[ -s "$f" ] || { cliphist decode "$1" > "$f.$$" && mv "$f.$$" "$f"; } || { rm -f "$f.$$"; exit 1; }; echo "$f"'

    function clearAll() {
        // cliphist repart de l'id 1 après un effacement : les miniatures
        // doivent partir avec, sinon d'anciennes images réapparaîtraient
        clearProc.command = ["sh", "-c", 'cliphist wipe; rm -rf "$XDG_RUNTIME_DIR/lumishell-clip"'];
        clearProc.running = true;
    }

    Process { id: copyProc; command: [] }
    Process { id: deleteProc; command: []; onExited: root.refresh() }
    Process { id: clearProc; command: []; onExited: root.refresh() }
}
