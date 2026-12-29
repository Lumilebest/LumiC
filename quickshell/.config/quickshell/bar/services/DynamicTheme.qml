pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Pilote l'extraction de palette (scripts/extract-theme.sh : vips +
// analyse OKLab en Python, résultats mis en cache) à chaque changement de fond d'écran et écrit le
// résultat dans ~/.config/lumishell/dynamic-theme.json, que
// Theme.qml lit en remplacement du thème statique de config/theme.json
// quand Store.dynamicThemeEnabled est actif.
//
// Flux : WallpaperX.setWallpaper() -> awww applique le fond -> une
// fois la transition terminée (setProc.onExited côté WallpaperX),
// WallpaperX appelle DynamicTheme.extractFrom(path) -> ce singleton
// lance extract-theme.sh en arrière-plan -> écrit le JSON -> Theme.qml
// (qui surveille ce fichier via FileView.watchChanges) recharge et
// anime la transition vers les nouvelles couleurs.

Singleton {
    id: root

    readonly property string outputPath: Quickshell.env("HOME") + "/.config/lumishell/dynamic-theme.json"
    readonly property string scriptPath: Quickshell.shellDir + "/scripts/extract-theme.sh"

    property string pendingPath: ""
    property bool extracting: false
    property bool lastExtractFailed: false

    function extractFrom(imagePath) {
        if (!imagePath) return;
        if (root.extracting) {
            root.pendingPath = imagePath;
            return;
        }
        root.extracting = true;
        root.lastExtractFailed = false;
        // chemins passés en arguments (jamais interpolés dans le script shell)
        extractProc.command = ["sh", "-c", 'mkdir -p "$(dirname "$2")" && sh "$0" "$1" "$3" > "$2.tmp" && mv "$2.tmp" "$2" || { rm -f "$2.tmp"; exit 1; }',
            root.scriptPath, imagePath, root.outputPath, String(Store.wallpaperAccent)];
        extractProc.running = true;
    }

    Process {
        id: extractProc
        command: []
        onExited: (code) => {
            root.extracting = false;
            if (root.pendingPath) {
                const next = root.pendingPath;
                root.pendingPath = "";
                root.extractFrom(next);
                return;
            }
            root.lastExtractFailed = code !== 0;
            // code != 0 : script échoue proprement (image illisible,
            // magick absent, palette insuffisante) sans toucher au
            // fichier de sortie existant (le mv n'a lieu qu'en cas de
            // succès) -> Theme.qml garde simplement le thème précédent.
        }
    }
}
