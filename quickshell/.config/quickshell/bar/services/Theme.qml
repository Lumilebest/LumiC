pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Source de vérité unique du thème visuel. Deux sources possibles :
//   - config/theme.json       : thème statique "violet pastel" d'origine
//   - ~/.config/lumishell/dynamic-theme.json : généré par
//     DynamicTheme.qml à partir des couleurs dominantes du fond
//     d'écran courant (voir scripts/extract-theme.sh)
// Store.dynamicThemeEnabled choisit laquelle est active ; les deux
// FileView tournent en permanence (coût négligeable, lecture seule
// avec watch), seul le choix de lequel des deux alimente root.* change.
//
// Toute couleur exposée ici a un Behavior on color : comme la quasi-
// totalité du shell lit Services.Theme.xxx directement dans ses
// bindings (ex: `color: Services.Theme.bg`), animer la PROPRIÉTÉ DU
// SINGLETON suffit à faire transitionner TOUT le shell en douceur à
// chaque changement de thème, sans toucher aux dizaines de fichiers
// qui s'y réfèrent déjà.

Singleton {
    id: root

    readonly property int transitionMs: 650

    property color bg: "#1a1523"
    property color bgAlt: "#22192f"
    property color surface: "#2a1f3d"
    property color surfaceHi: "#43305c"
    property color accent: "#b388ff"
    property color accent2: "#f5a9d0"
    property color accent3: "#8ecae6"
    property color text: "#ece4f7"
    property color textDim: "#a99bc2"
    property color danger: "#ff6b81"
    property color success: "#7ee7a8"
    property color warning: "#ffd166"
    // Arrondis, fixes (les thèmes générés n'y touchent pas) :
    // radius = menus, îlots et tuiles ; radiusS = boutons, champs, lignes.
    readonly property real radius: 18
    readonly property real radiusS: 12
    property real panelOpacity: 0.96
    property string fontFamily: "Manrope"

    // Position de la barre : true = en bas de l'écran, false = en haut.
    // Les menus, l'info-bulle et les toasts s'adaptent automatiquement.
    // Réglable depuis le menu Contrôle.
    readonly property bool barBottom: Store.barBottom

    // Largeurs de menu : compact, standard, large
    readonly property int menuS: 360
    readonly property int menuM: 420
    readonly property int menuL: 720

    // --- Palette "cartoon doux" : une couleur par module de la barre ---
    // Pastels assez saturés pour bien se distinguer, mais clairs et peu
    // agressifs. Fixe (ne suit pas le thème dynamique du fond d'écran) :
    // chaque module garde toujours la même couleur, on le repère d'un coup d'œil.
    // false = tous les modules prennent la même couleur (accent du thème) ;
    // true = une couleur pastel différente par module.
    readonly property bool multiColor: false

    readonly property color lavender: multiColor ? "#b9a6ff" : accent
    readonly property color sky:      multiColor ? "#8ecbff" : accent
    readonly property color mint:     multiColor ? "#86e3b8" : accent
    readonly property color peach:    multiColor ? "#ffb48f" : accent
    readonly property color butter:   multiColor ? "#f7da84" : accent
    readonly property color pink:     multiColor ? "#ff9fc9" : accent
    readonly property color coral:    multiColor ? "#ff8e8e" : accent
    readonly property color aqua:     multiColor ? "#7fdcdc" : accent
    readonly property color periwinkle: multiColor ? "#a3b2ff" : accent

    // Accent des menus : la couleur du module qui a ouvert le popup
    // (Pill/IconButton.hue), sinon l'accent du thème.
    readonly property color popupAccent: {
        if (!multiColor || typeof PopupManager === "undefined") return accent;
        const h = PopupManager.activeAnchor?.hue;
        return h !== undefined && h !== null ? h : accent;
    }

    // --- Transparence des menus ---
    // glassBg   : opacité du fond des menus (le flou vient de la règle de
    //             calque Hyprland sur "lumishell-bar", voir hyprland.lua)
    // glassTile : opacité des tuiles dans les menus
    // 1 = tout opaque (désactive l'effet), 0.6 = très vitreux.
    property real glassBg: 0.96
    property real glassTile: 1.0
    readonly property color tileColor: Qt.rgba(surface.r, surface.g, surface.b, glassTile)
    // corps de la matière visqueuse (barre, menus) : voir components/Goo.qml
    readonly property color gooColor: Qt.rgba(bg.r, bg.g, bg.b, 0.96)
    readonly property color hairline: Qt.rgba(text.r, text.g, text.b, 0.10)   // filets et contours

    Behavior on bg { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on bgAlt { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on surface { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on surfaceHi { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on accent { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on accent2 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on accent3 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on text { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on textDim { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on danger { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on success { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on warning { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on panelOpacity { NumberAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }

    function applyData(data) {
        root.bg = data.bg;
        root.bgAlt = data.bgAlt;
        root.surface = data.surface;
        root.surfaceHi = data.surfaceHi ?? data.surface;
        root.accent = data.accent;
        root.accent2 = data.accent2;
        root.accent3 = data.accent3;
        root.text = data.text;
        root.textDim = data.textDim;
        root.danger = data.danger;
        root.success = data.success;
        root.warning = data.warning;
        root.panelOpacity = data.opacity;
        if (data.glassBg !== undefined) root.glassBg = data.glassBg;
        if (data.glassTile !== undefined) root.glassTile = data.glassTile;
    }

    // Réapplique la source active (statique ou dynamique) selon
    // Store.dynamicThemeEnabled — appelé au démarrage, au rechargement
    // de l'un des deux fichiers, et quand l'utilisateur bascule le mode.
    function refreshFromActiveSource() {
        // réglages pas encore lus : dynamicThemeEnabled ne vaut que son défaut
        if (!Store.ready) return;
        if (Store.dynamicThemeEnabled && dynamicAdapter.lastLoadSucceeded) {
            root.applyData(dynamicAdapter.lastData);
            root.syncSystemTheme(dynamicAdapter.path);
        } else if (staticAdapter.lastLoadSucceeded) {
            root.applyData(staticAdapter.lastData);
            root.syncSystemTheme(staticAdapter.path);
        }
    }

    Connections {
        target: Store
        function onReadyChanged() { root.refreshFromActiveSource(); }
        function onDynamicThemeEnabledChanged() { root.refreshFromActiveSource(); }
    }

    // --- Thème système (GTK3/GTK4/Qt/KDE) aligné sur la palette active ---
    // scripts/apply-system-theme.sh propage les couleurs à Firefox,
    // aux applis GTK, Qt (qt5ct/qt6ct) et KDE (Dolphin...). Regroupé
    // par un court délai : au démarrage les deux FileView se chargent
    // coup sur coup. Le script ne fait rien si la palette n'a pas changé.
    readonly property string systemThemeScript: Quickshell.shellDir + "/scripts/apply-system-theme.sh"
    property string systemThemeSource: ""

    function syncSystemTheme(path) {
        root.systemThemeSource = path;
        systemThemeTimer.restart();
    }

    Timer {
        id: systemThemeTimer
        interval: 400
        onTriggered: {
            // un passage déjà en cours : on réessaie juste après
            if (systemThemeProc.running) { restart(); return; }
            systemThemeProc.command = ["sh", root.systemThemeScript, root.systemThemeSource];
            systemThemeProc.running = true;
        }
    }

    Process {
        id: systemThemeProc
        command: []
        // 75 = un autre passage tient le verrou : le script l'a déjà attendu
        // 10 s, on repart donc sans risque de boucle serrée
        onExited: (code) => { if (code === 75) systemThemeTimer.restart(); }
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim().length > 0) console.warn("apply-system-theme:", this.text.trim())
        }
    }

    readonly property var accentChoices: dynamicAdapter.lastData.accentChoices ?? []
    readonly property int accentIndex: dynamicAdapter.lastData.accentIndex ?? 0

    function selectAccent(index) {
        if (!WallpaperX.lastAppliedPath || index < 0 || index >= accentChoices.length) return;
        Store.wallpaperAccent = index;
        DynamicTheme.extractFrom(WallpaperX.lastAppliedPath);
    }

    function setDynamicEnabled(enabled) {
        Store.dynamicThemeEnabled = enabled;
        root.refreshFromActiveSource();
        // réactivé : régénère la palette depuis le fond actuel (utile après une mise à jour de l'algorithme)
        if (enabled && WallpaperX.lastAppliedPath) DynamicTheme.extractFrom(WallpaperX.lastAppliedPath);
    }

    FileView {
        id: staticAdapter
        property bool lastLoadSucceeded: false
        property var lastData: ({})
        path: Quickshell.shellDir + "/config/theme.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                staticAdapter.lastData = JSON.parse(text());
                staticAdapter.lastLoadSucceeded = true;
            } catch (e) {
                staticAdapter.lastLoadSucceeded = false;
            }
            root.refreshFromActiveSource();
        }
    }

    FileView {
        id: dynamicAdapter
        property bool lastLoadSucceeded: false
        property var lastData: ({})
        path: Quickshell.env("HOME") + "/.config/lumishell/dynamic-theme.json"
        watchChanges: true
        printErrors: false // absent au premier lancement, avant le 1er changement de wallpaper : normal, pas une erreur à logguer
        onFileChanged: reload()
        onLoaded: {
            try {
                dynamicAdapter.lastData = JSON.parse(text());
                dynamicAdapter.lastLoadSucceeded = true;
            } catch (e) {
                dynamicAdapter.lastLoadSucceeded = false;
            }
            root.refreshFromActiveSource();
        }
        onLoadFailed: dynamicAdapter.lastLoadSucceeded = false
    }
}
