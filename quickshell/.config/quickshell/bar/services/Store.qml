pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Préférences persistantes du shell (écran choisi pour la barre, disque
// affiché dans le module Storage, mode diaporama wallpaper, etc).
// Pattern officiel FileView + JsonAdapter : onAdapterUpdated déclenche
// l'écriture automatiquement dès qu'une propriété change, pas besoin
// d'appeler writeAdapter() nous-mêmes à chaque binding.

Singleton {
    id: root

    property alias barScreenName: adapter.barScreenName
    property alias selectedDiskMount: adapter.selectedDiskMount
    property alias diskDisplayMode: adapter.diskDisplayMode
    property alias cpuDisplayMode: adapter.cpuDisplayMode
    property alias ramDisplayMode: adapter.ramDisplayMode
    property alias gpuDisplayMode: adapter.gpuDisplayMode
    property alias gpuSelected: adapter.gpuSelected
    property alias wallpaperMode: adapter.wallpaperMode
    property alias slideshowIntervalSec: adapter.slideshowIntervalSec
    property alias wallpaperFolder: adapter.wallpaperFolder
    property alias wallpaperFillMode: adapter.wallpaperFillMode
    property alias wallpaperTargetScreen: adapter.wallpaperTargetScreen
    property alias wallpaperTransition: adapter.wallpaperTransition
    property alias wallpaperFavorites: adapter.wallpaperFavorites
    property alias batteryRulesV2: adapter.batteryRulesV2
    property alias batteryManualOverride: adapter.batteryManualOverride
    property alias nightLightEnabled: adapter.nightLightEnabled
    property alias nightLightTemperature: adapter.nightLightTemperature
    property alias notificationHistory: adapter.notificationHistory
    property alias wallpaperTransitionDuration: adapter.wallpaperTransitionDuration
    property alias wallpaperTransitionPosition: adapter.wallpaperTransitionPosition
    property alias wallpaperRandomTransition: adapter.wallpaperRandomTransition
    property alias launcherUsage: adapter.launcherUsage
    property alias wallpaperAccent: adapter.wallpaperAccent
    property alias dynamicThemeEnabled: adapter.dynamicThemeEnabled
    property alias uiSounds: adapter.uiSounds
    property alias uiSoundVolume: adapter.uiSoundVolume
    property alias idleDisabled: adapter.idleDisabled
    property alias gameModeSaved: adapter.gameModeSaved
    property alias gameModeSession: adapter.gameModeSession
    property alias autoQuiet: adapter.autoQuiet
    property alias updatesAutoDownload: adapter.updatesAutoDownload
    property alias shellAutoUpdate: adapter.shellAutoUpdate
    property alias pkgSearchInstaller: adapter.pkgSearchInstaller
    property alias newsReadUntil: adapter.newsReadUntil
    property alias trayCollapsed: adapter.trayCollapsed
    property alias barBottom: adapter.barBottom
    property alias barPercent: adapter.barPercent

    // true dès que store.json a été lu (ou s'est avéré absent). shell.qml
    // attend ce flag avant de créer les fenêtres : sinon elles naissent
    // sur screens[0] puis basculent sur l'écran enregistré via
    // QWindow::setScreen() -> crash Quickshell au démarrage/rechargement.
    property bool ready: false
    Timer { interval: 1500; running: !root.ready; onTriggered: root.ready = true } // filet de sécurité

    Process {
        running: true
        // dossier 700 + store.json 600 : il contient le corps des notifications
        command: ["sh", "-c", "d=\"$HOME/.config/lumishell\"; mkdir -p \"$d\" && chmod 700 \"$d\" && { [ ! -e \"$d/store.json\" ] || chmod 600 \"$d/store.json\"; }"]
    }

    // JSON invalide (faute de frappe à la main, disque abîmé) : l'adaptateur
    // garde ses valeurs et la prochaine écriture remplace le fichier. On en
    // garde donc une copie avant, et on prévient.
    property bool _unreadable: false
    function _keepInvalid(content) {
        if (!content.trim()) return;
        try { JSON.parse(content); return; } catch (e) { console.warn("store.json invalide :", e); }
        invalidCopy.setText(content);
        // délai : au démarrage, le serveur de notifications n'est pas encore prêt
        Quickshell.execDetached(["sh", "-c", 'sleep 3; notify-send -u critical -- "LumiShell" "$1"', "sh",
            "store.json contient une erreur : réglages ignorés, copie gardée dans ~/.config/lumishell/store.json.invalide"]);
    }
    FileView {
        id: invalidCopy
        path: Quickshell.env("HOME") + "/.config/lumishell/store.json.invalide"
        preload: false
        printErrors: false
        blockWrites: true
    }

    FileView {
        id: fileView
        path: Quickshell.env("HOME") + "/.config/lumishell/store.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onAdapterUpdated: if (!root._unreadable) writeAdapter()
        onLoaded: {
            root._unreadable = false;
            root._keepInvalid(text());
            root.ready = true;
        }
        onLoadFailed: (error) => {
            root.ready = true;
            if (error === FileViewError.FileNotFound) { root._unreadable = false; writeAdapter(); return; }
            // présent mais illisible (droits, disque) : ne pas l'écraser
            root._unreadable = true;
            console.warn("store.json illisible, réglages non enregistrés :", FileViewError.toString(error));
        }

        JsonAdapter {
            id: adapter
            property var gameModeSaved: ({})     // réglages Hyprland d'origine pendant le mode jeu ({} = inactif)
            property string gameModeSession: ""   // session Hyprland où le mode jeu a été activé
            property bool autoQuiet: true         // silence auto en plein écran / partage d'écran
            property string barScreenName: ""
            property string selectedDiskMount: "/"
            property string diskDisplayMode: "used"  // used | free | effective
            property string cpuDisplayMode: "load"   // load | temp | freq
            property string ramDisplayMode: "used"   // used | free | swap
            property string gpuDisplayMode: "load"   // load | temp | vram
            property string gpuSelected: ""          // "" = auto | nvidia | amd | intel
            property string wallpaperMode: "static"  // static | slideshow
            property int slideshowIntervalSec: 300
            property string wallpaperFolder: ""
            property string wallpaperFillMode: "crop"      // crop | fit | no
            property string wallpaperTargetScreen: ""       // "" = tous les écrans
            property string wallpaperTransition: "grow"
            property var wallpaperFavorites: []
            property var batteryRulesV2: []
            property bool batteryManualOverride: false
            property bool nightLightEnabled: false
            property int nightLightTemperature: 4500
            property var notificationHistory: []
            property real wallpaperTransitionDuration: 1.2
            property string wallpaperTransitionPosition: "center"
            property bool wallpaperRandomTransition: false
            property var launcherUsage: ({})
            property int wallpaperAccent: 0
            property bool dynamicThemeEnabled: true // thème adapté au fond d'écran (voir DynamicTheme.qml)
            property bool uiSounds: true            // sons de clic / survol (voir Sounds.qml)
            property real uiSoundVolume: 0.5
            property bool idleDisabled: false       // veille auto coupée (voir Idle.qml)
            property bool updatesAutoDownload: true // pré-téléchargement des MAJ en arrière-plan (voir UpdatesX.qml)
            property bool shellAutoUpdate: true     // mise à jour du shell depuis son dépôt (voir ShellUpdate.qml)
            property bool barBottom: false          // barre en bas de l'écran
            property bool barPercent: false         // pourcentages dans la barre (sinon jauges et icônes)
            property bool trayCollapsed: false      // icônes du tray repliées derrière le chevron
            property double newsReadUntil: 0        // date (ms) de la dernière annonce Arch marquée comme lue
            property string pkgSearchInstaller: ""  // installeur choisi pour chercher des paquets (voir PkgSearch.qml)
        }
    }
}
