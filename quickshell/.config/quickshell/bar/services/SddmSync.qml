pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Garde l'écran de connexion (thème SDDM « lumishell », dossier sddm/ du
// dépôt) assorti au shell : relance scripts/sddm-sync.sh quand la palette,
// le fond, la position de la barre ou config/sddm.conf changent.
// Sans effet si le thème n'est pas installé.

Singleton {
    id: root

    readonly property string dynamicPath: Quickshell.env("HOME") + "/.config/lumishell/dynamic-theme.json"
    readonly property string staticPath: Quickshell.shellDir + "/config/theme.json"
    readonly property string inputs: [Store.dynamicThemeEnabled, Store.barBottom, WallpaperX.lastAppliedPath].join("|")
    onInputsChanged: root.sync()

    function sync() { delay.restart(); }

    // Regroupe les changements rapprochés (fond puis palette)
    Timer {
        id: delay
        interval: 1500
        onTriggered: {
            if (proc.running || !Store.ready) { restart(); return; }
            proc.command = ["sh", Quickshell.shellDir + "/scripts/sddm-sync.sh",
                Store.dynamicThemeEnabled ? root.dynamicPath : root.staticPath,
                WallpaperX.lastAppliedPath, Store.barBottom ? "bottom" : "top"];
            proc.running = true;
        }
    }
    Process {
        id: proc
        command: []
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length > 0) console.warn("sddm-sync:", this.text.trim())
        }
    }

    FileView { path: root.dynamicPath; watchChanges: true; printErrors: false; onFileChanged: { reload(); root.sync(); } }
    FileView { path: root.staticPath; watchChanges: true; printErrors: false; onFileChanged: { reload(); root.sync(); } }
    FileView { path: Quickshell.shellDir + "/config/sddm.conf"; watchChanges: true; printErrors: false; onFileChanged: { reload(); root.sync(); } }
}
