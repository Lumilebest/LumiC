pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Réglages de l'écran de verrouillage, lus dans config/lock.json
// (rechargement à chaud). "widgets" = liste ordonnée de fichiers de
// modules/lock/widgets/<Nom>.qml : ajouter un fichier + son nom ici
// suffit pour brancher un nouveau module.

Singleton {
    id: root

    property var widgets: ["Clock", "Weather", "Media", "Battery", "Notifications"]
    property bool blur: true
    property real blurAmount: 1.0
    property real dim: 0.45
    property bool showWallpaper: true
    property bool showUser: true
    property bool showMediaTitle: false   // titre, artiste et pochette visibles sans mot de passe
    property int clockSize: 96
    property string timeFormat: "HH:mm"
    property string dateFormat: "dddd d MMMM"

    FileView {
        path: Quickshell.shellDir + "/config/lock.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (Array.isArray(d.widgets)) root.widgets = d.widgets;
                root.blur = d.blur ?? root.blur;
                root.blurAmount = d.blurAmount ?? root.blurAmount;
                root.dim = d.dim ?? root.dim;
                root.showWallpaper = d.showWallpaper ?? root.showWallpaper;
                root.showUser = d.showUser ?? root.showUser;
                root.showMediaTitle = d.showMediaTitle ?? root.showMediaTitle;
                root.clockSize = d.clockSize ?? root.clockSize;
                root.timeFormat = d.timeFormat ?? root.timeFormat;
                root.dateFormat = d.dateFormat ?? root.dateFormat;
            } catch (e) {}
        }
    }
}
