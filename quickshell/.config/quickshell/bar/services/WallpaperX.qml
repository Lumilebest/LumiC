pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Gestion des fonds d'écran via awww/awww-daemon. Supporte : sélection
// par écran (-o), mode d'affichage (--resize crop|fit|no), statique ou
// diaporama avec intervalle configurable (Store.slideshowIntervalSec).

Singleton {
    id: root

    // état par écran : { "DP-1": "/path/to/wall.jpg", ... }
    property var currentPerScreen: ({})
    property var folderContents: []  // [path,...]
    // miniatures en cache : { "/chemin/source.jpg": "~/.cache/lumishell/wall-thumbs/<md5>.jpg" }
    // (scripts/wall-thumbs.sh) — la galerie ne décode plus les fonds 4K complets
    property var thumbs: ({})
    function thumbFor(path) { return root.thumbs[path] || path; }
    property var favorites: Store.wallpaperFavorites || []

    readonly property string resizeMode: Store.wallpaperFillMode || "crop"  // crop|fit|no
    readonly property string transitionType: Store.wallpaperTransition || "grow"
    readonly property bool randomTransition: Store.wallpaperRandomTransition || false

    function toggleRandomTransition() {
        Store.wallpaperRandomTransition = !root.randomTransition;
    }

    // Choisit le type de transition à utiliser pour CE changement de
    // fond d'écran : soit le type fixe choisi par l'utilisateur, soit
    // un type piochée aléatoirement parmi transitionOptions si le mode
    // aléatoire est actif.
    function pickTransitionType() {
        if (!root.randomTransition) return root.transitionType;
        const opts = root.transitionOptions;
        return opts[Math.floor(Math.random() * opts.length)].k;
    }
    readonly property real transitionDuration: Store.wallpaperTransitionDuration || 1.2  // secondes
    readonly property string transitionPosition: Store.wallpaperTransitionPosition || "center"

    readonly property var transitionOptions: [
        { k: "grow", l: "Croissance" },
        { k: "wipe", l: "Balayage" },
        { k: "outer", l: "Cercle" },
        { k: "fade", l: "Fondu" },
        { k: "left", l: "Gauche" },
        { k: "right", l: "Droite" }
    ]

    // positions de départ pertinentes pour grow/outer (un point precis)
    // et wipe/left/right (un côté) ; ignorée par fade qui n'a pas de
    // point de départ.
    readonly property var positionOptions: [
        { k: "center", l: "Centre" },
        { k: "top", l: "Haut" },
        { k: "bottom", l: "Bas" },
        { k: "left", l: "Gauche" },
        { k: "right", l: "Droite" },
        { k: "top-left", l: "Coin ↖" },
        { k: "top-right", l: "Coin ↗" },
        { k: "bottom-left", l: "Coin ↙" },
        { k: "bottom-right", l: "Coin ↘" }
    ]

    function setTransitionDuration(seconds) {
        Store.wallpaperTransitionDuration = Math.max(0.2, Math.min(4, seconds));
    }
    function setTransitionPosition(pos) {
        Store.wallpaperTransitionPosition = pos;
    }

    // Chemin en cours d'application (le temps de la transition awww),
    // utilisé par l'UI pour afficher un état "en cours" sur la miniature
    // cliquée avant que le fond ne soit réellement changé.
    property string applyingPath: ""
    property string lastAppliedPath: ""
    // demandes reçues pendant qu'awww travaille, une par écran ("" = tous) :
    // relancer un Process déjà en cours est sans effet, elles seraient perdues
    property var _queued: []

    function setWallpaper(path, screenName) {
        if (setProc.running) {
            const s = screenName || "";
            root._queued = (s ? root._queued.filter(q => q.screen !== s) : []).concat([{ path: path, screen: s }]);
            return;
        }
        root.applyingPath = path;
        const args = ["img", path];
        if (screenName) args.push("-o", screenName);
        args.push("--resize", root.resizeMode, "--transition-type", root.pickTransitionType(),
                  "--transition-duration", root.transitionDuration.toFixed(1),
                  "--transition-pos", root.transitionPosition);
        setProc.command = ["awww"].concat(args);
        setProc.running = true;

        const updated = Object.assign({}, root.currentPerScreen);
        if (screenName) {
            updated[screenName] = path;
        } else {
            for (const s of Quickshell.screens) updated[s.name] = path;
        }
        root.currentPerScreen = updated;
    }

    // Applique un fond d'écran aléatoire immédiatement (bouton manuel,
    // indépendant du diaporama automatique).
    function shuffleNow(screenName) {
        if (root.folderContents.length === 0) return;
        // jamais deux fois de suite la même image
        const cur = screenName ? root.currentPerScreen[screenName] : root.lastAppliedPath;
        const others = root.folderContents.filter(p => p !== cur);
        const list = others.length > 0 ? others : root.folderContents;
        root.setWallpaper(list[Math.floor(Math.random() * list.length)], screenName);
    }

    function toggleFavorite(path) {
        const favs = root.favorites.slice();
        const i = favs.indexOf(path);
        if (i >= 0) favs.splice(i, 1); else favs.push(path);
        root.favorites = favs;
        Store.wallpaperFavorites = favs;
    }
    function isFavorite(path) {
        return root.favorites.includes(path);
    }

    // Retire un fond d'écran de la liste affichée sans supprimer le
    // fichier réel du disque (juste masqué de cette session — un
    // rescan du dossier le ferait réapparaître, c'est un "retirer de
    // la vue" temporaire plutôt qu'une suppression destructive).
    function hideFromList(path) {
        root.folderContents = root.folderContents.filter(p => p !== path);
        if (root.isFavorite(path)) root.toggleFavorite(path);
    }

    // Ouvre le dossier des fonds d'écran dans le gestionnaire de
    // fichiers par défaut du système (xdg-open est standard sur
    // toutes les distributions, contrairement à un binaire précis
    // comme dolphin/nautilus/thunar).
    function openFolder() {
        const folder = Store.wallpaperFolder || (Quickshell.env("HOME") + "/Pictures/Wallpaper");
        openFolderProc.command = ["xdg-open", folder];
        openFolderProc.running = true;
    }
    Process { id: openFolderProc; command: [] }

    function _applyNext() {
        if (root._queued.length === 0 || setProc.running) return;
        const next = root._queued[0];
        root._queued = root._queued.slice(1);
        clearApplyingTimer.stop();
        root.setWallpaper(next.path, next.screen);
    }
    Process {
        id: setProc
        command: []
        onExited: (code) => {
            // awww a échoué (daemon absent, image illisible) : rien n'a changé,
            // pas d'extraction de palette sur un fond qui n'est pas affiché
            if (code !== 0) { root.applyingPath = ""; Qt.callLater(root._applyNext); return; }
            root.lastAppliedPath = root.applyingPath;
            // Déclenche l'extraction de palette (thème dynamique) sur
            // le fond réellement appliqué — après awww, pas avant, pour
            // ne jamais analyser un chemin qui pourrait échouer côté
            // compositeur. Sans effet si Store.dynamicThemeEnabled est
            // à false (DynamicTheme écrit quand même le fichier, mais
            // Theme.qml ignore cette source tant que le mode n'est pas
            // activé — permet de garder la dernière extraction prête
            // dès que l'utilisateur réactive le mode dynamique).
            DynamicTheme.extractFrom(root.lastAppliedPath);
            clearApplyingTimer.restart();
            Qt.callLater(root._applyNext);
        }
    }

    // laisse la marque "appliqué" visible un court instant après la fin
    // de la transition awww, avant de revenir à l'état normal
    Timer {
        id: clearApplyingTimer
        interval: 900
        onTriggered: {
            root.applyingPath = "";
        }
    }

    function listFolder() {
        const folder = Store.wallpaperFolder || (Quickshell.env("HOME") + "/Pictures/Wallpaper");
        listProc.command = ["find", "-L", folder, "-maxdepth", "1", "-type", "f",
            "-iregex", ".*\\.\\(jpg\\|jpeg\\|png\\|webp\\|gif\\)"];
        listProc.running = true;
    }

    // Ouvre un sélecteur de dossier natif (zenity, avec repli kdialog)
    // pour choisir où chercher les fonds d'écran.
    function pickFolder() {
        pickFolderProc.command = ["sh", "-c",
            `if command -v zenity >/dev/null 2>&1; then ` +   // et non « || » : annuler zenity ouvrait kdialog
            `zenity --file-selection --directory --title="Choisir le dossier des fonds d'écran" 2>/dev/null; ` +
            `else kdialog --getexistingdirectory 2>/dev/null; fi`];
        pickFolderProc.running = true;
    }

    Process {
        id: pickFolderProc
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                const path = this.text.trim();
                if (path.length > 0) {
                    Store.wallpaperFolder = path;
                    root.listFolder();
                }
            }
        }
    }

    // Ouvre un sélecteur de FICHIER image (pas juste un dossier), pour
    // appliquer directement une image précise sans passer par le dossier
    // surveillé — peut venir de n'importe où sur le disque.
    function pickImage(screenName) {
        pickImageProc.screenName = screenName;
        pickImageProc.command = ["sh", "-c",
            `if command -v zenity >/dev/null 2>&1; then ` +
            `zenity --file-selection --title="Choisir un fond d'écran" ` +
            `--file-filter="Images | *.jpg *.jpeg *.png *.webp *.gif *.bmp" 2>/dev/null; ` +
            `else kdialog --getopenfilename . "Images (*.jpg *.jpeg *.png *.webp *.gif *.bmp)" 2>/dev/null; fi`];
        pickImageProc.running = true;
    }

    Process {
        id: pickImageProc
        property string screenName: ""
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                const path = this.text.trim();
                if (path.length > 0) root.setWallpaper(path, pickImageProc.screenName);
            }
        }
    }

    Process {
        id: listProc
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                root.folderContents = this.text.trim().split("\n").filter(l => l.length > 0);
                root.resolveCurrent();
                if (root.folderContents.length > 0) {
                    thumbsProc.command = ["sh", Quickshell.shellDir + "/scripts/wall-thumbs.sh"].concat(root.folderContents);
                    thumbsProc.running = true;
                }
            }
        }
    }

    Process {
        id: thumbsProc
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                const map = {};
                for (const line of this.text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab > 0) map[line.slice(0, tab)] = line.slice(tab + 1);
                }
                root.thumbs = map;
            }
        }
    }

    // Au démarrage : relit le fond affiché par awww sur chaque écran
    // (awww-daemon le restaure lui-même depuis son cache) pour que la
    // galerie marque le bon fond et que le thème dynamique puisse être
    // régénéré sans avoir à re-cliquer dessus.
    property var awwwState: ({})
    Process {
        id: queryProc
        command: ["awww", "query"]
        stdout: StdioCollector {
            onStreamFinished: {
                const st = {};
                for (const line of this.text.split("\n")) {
                    const m = line.match(/^:?\s*([^:\s]+):.*currently displaying: image: (.+)$/);
                    if (m) st[m[1]] = m[2].trim();
                }
                root.awwwState = st;
                root.resolveCurrent();
            }
        }
    }

    // awww donne le chemin réel (liens symboliques résolus) : on le
    // rattache à l'entrée de la galerie de même nom de fichier.
    function resolveCurrent() {
        const names = Object.keys(root.awwwState);
        if (names.length === 0) return;
        const byName = {};
        for (const p of root.folderContents) byName[p.slice(p.lastIndexOf("/") + 1)] = p;
        const cur = Object.assign({}, root.currentPerScreen);
        let last = "";
        for (const n of names) {
            if (cur[n]) continue;  // déjà changé depuis le démarrage
            const real = root.awwwState[n];
            cur[n] = byName[real.slice(real.lastIndexOf("/") + 1)] || real;
            last = last || cur[n];
        }
        root.currentPerScreen = cur;
        if (!root.lastAppliedPath && last) {
            root.lastAppliedPath = last;
            // palette du fond actuel (instantané si déjà en cache) : prend
            // en compte une mise à jour de l'algorithme dès le démarrage
            if (Store.dynamicThemeEnabled) DynamicTheme.extractFrom(last);
        }
    }

    Timer {
        interval: Math.max(30, Store.slideshowIntervalSec || 300) * 1000
        running: Store.wallpaperMode === "slideshow" && root.folderContents.length > 0 && !GameMode.gameRunning
        repeat: true
        onTriggered: root.shuffleNow("")
    }

    Component.onCompleted: {
        queryProc.running = true;
        listFolder();
    }
}
