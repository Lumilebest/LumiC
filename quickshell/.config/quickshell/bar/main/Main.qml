import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import qs.services as Services
import qs.modules.bar as Bar
// chargés par Services.Parts ; importés pour que Quickshell surveille leurs fichiers
import qs.modules.osd
import qs.modules.lock
import qs.modules.launcher
import qs.modules.panels
import qs.components as Components
// Le shell lui-même, chargé par shell.qml. La barre suit Services.Store.barScreenName (choisi via
// le module Settings dans l'îlot droit) ; "" = premier écran de la liste.

Scope {
    id: root

    Component.onCompleted: {
        // un service qui échoue ne doit pas empêcher les suivants de démarrer
        const start = [
            // Force l'instanciation du singleton dès le démarrage : sinon
            // QML ne le crée qu'à la première utilisation (ouverture du
            // popup luminosité), donc son Component.onCompleted et sa
            // détection de binaire n'arrivaient jamais tout seuls au boot.
            () => Services.NightLight.available,
            () => Services.LockConfig.widgets, // charge config/lock.json avant le premier verrouillage
            () => Services.Brightness.level, // instancie le service (IPC + polling) dès le boot
            () => Services.DynamicTheme.outputPath, // instancie tôt : crée ~/.config/lumishell si absent
            () => Services.SddmSync.inputs, // écran de connexion assorti (sans effet si le thème SDDM n'est pas installé)
            () => Services.Idle.enabled, // instancie tôt : rétablit "veille coupée" dès le boot
            () => Services.ShellUpdate.available, // surveille le dépôt du shell dès le boot
            () => Services.Sounds.warmUp(), // init audio Qt différée (sinon le 1er son fige la barre ~1 s)
            () => Services.BatteryRules.rules, // les règles batterie doivent tourner même si le menu Énergie n'est jamais ouvert
            () => Services.WallpaperX.folderContents, // instancie tôt : diaporama actif, fond courant (awww query) et miniatures prêts dès le boot
        ];
        for (const w of root.windows) Services.Parts.create("modules/" + w + ".qml", root);
        for (const f of start) {
            try { f(); } catch (e) { console.warn("démarrage d'un service :", e); }
        }
    }

    readonly property var targetScreen: {
        const wanted = Services.Store.barScreenName;
        if (!wanted) return Quickshell.screens[0] ?? null;
        return Quickshell.screens.find(s => s.name === wanted) ?? Quickshell.screens[0] ?? null;
    }

    // Les fenêtres sont recréées (pas déplacées) quand l'écran cible
    // change : modifier `screen` sur une PanelWindow déjà mappée fait
    // crasher Quickshell (QWindow::setScreen). Variants détruit l'ancienne
    // instance et en crée une neuve sur le bon écran. On attend aussi que
    // Store soit chargé pour ne pas naître d'abord sur screens[0].
    Variants {
        model: Services.Store.ready && root.targetScreen ? [root.targetScreen] : []

        Scope {
            id: win
            required property var modelData

            // --- Barre : surface de 48 px seulement ---
            // Avant, la fenêtre de la barre couvrait TOUT l'écran (le popup
            // vivait dedans) : chaque changement (horloge, CPU, titre qui
            // défile…) faisait redessiner une surface 3440x1440 par Qt, puis
            // re-composer + re-flouter cette surface par Hyprland. Maintenant
            // la barre ne fait que sa hauteur utile ; le popup et l'info-bulle
            // vivent dans `popupWin` (plus bas), mappée UNIQUEMENT quand elle
            // affiche quelque chose. Les animations du popup restent internes
            // à une seule surface : glissement/redimensionnement intacts.
            PanelWindow {
                id: bar
                screen: win.modelData
                WlrLayershell.namespace: "lumishell-bar"
                WlrLayershell.layer: WlrLayer.Top

                anchors { top: !Services.Theme.barBottom; bottom: Services.Theme.barBottom; left: true; right: true }
                implicitHeight: 48
                color: "transparent"
                exclusiveZone: 46

                // zone cliquable = les îlots ; le vide entre eux laisse
                // passer les clics vers le bureau
                mask: Region {
                    item: leftIsland
                    Region { item: centerIsland }
                    Region { item: rightIsland }
                }

                Item {
                    anchors.fill: parent

                    // La matière : les îlots se raccordent en douceur au bord de
                    // l'écran. Ceux des côtés débordent pour se fondre dans le coin.
                    Components.BarGoo {
                        id: barGoo
                        anchors.fill: parent
                        function blob(l, r) { return Qt.vector4d((l + r) / 2, 12, (r - l) / 2, 32); }
                        Binding { target: Services.PopupManager; property: "islandL"; value: barGoo.blob(-40, leftIsland.x + leftIsland.width) }
                        Binding { target: Services.PopupManager; property: "islandC"; value: barGoo.blob(centerIsland.x, centerIsland.x + centerIsland.width) }
                        Binding { target: Services.PopupManager; property: "islandR"; value: barGoo.blob(rightIsland.x, barGoo.width + 40) }
                    }

                    Bar.LeftIsland {
                        id: leftIsland
                        anchors.left: parent.left
                        anchors.leftMargin: 6
                        y: Services.Theme.barBottom ? parent.height - height + 1 : -1   // centré dans la matière visible (44 px)
                    }
                    Bar.CenterIsland {
                        id: centerIsland
                        // centré, mais repoussé si un îlot latéral s'élargit
                        // (SSID long, débit, icônes…) : jamais de chevauchement
                        x: {
                            const ideal = (parent.width - width) / 2;
                            const minX = leftIsland.x + leftIsland.width + 8;
                            const maxX = rightIsland.x - width - 8;
                            return maxX < minX ? ideal : Math.max(minX, Math.min(maxX, ideal));
                        }
                        y: Services.Theme.barBottom ? parent.height - height + 1 : -1   // centré dans la matière visible (44 px)
                    }
                    Bar.RightIsland {
                        id: rightIsland
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        y: Services.Theme.barBottom ? parent.height - height + 1 : -1   // centré dans la matière visible (44 px)
                    }
                }
            }

            // --- Popup partagé + info-bulle : surface plein écran, mappée
            // seulement pendant l'affichage (et le fondu de sortie). Elle
            // ignore la zone exclusive de la barre pour partager le même
            // repère : seul un décalage vertical (barre en bas) sépare les
            // coordonnées des tuiles de celles du popup.
            PanelWindow {
                id: popupWin
                screen: win.modelData
                WlrLayershell.namespace: "lumishell-popup"
                WlrLayershell.layer: WlrLayer.Top
                // champs de saisie des menus (mot de passe Wi-Fi, règles
                // batterie…) : focus clavier au clic, jamais volé sinon
                WlrLayershell.keyboardFocus: Services.PopupManager.visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
                exclusionMode: ExclusionMode.Ignore
                anchors { top: true; bottom: true; left: true; right: true }
                color: "transparent"
                // Mappée UNIQUEMENT pour un menu (ouvert ou en fondu de sortie,
                // piloté par des Timer, jamais par une animation). Avant,
                // l'info-bulle vivait ici aussi et gardait la surface mappée via
                // `tooltip.visible` (= opacity > 0) : si l'animation de fondu
                // calait (surface non redessinée, autre écran au premier plan…),
                // la surface plein écran restait mappée sans rien afficher, avec
                // le mask du DERNIER menu (Quickshell ne propage pas toujours le
                // passage à une Region vide) -> zone invisible qui mangeait les
                // clics à l'endroit du menu fermé.
                visible: Services.PopupManager.visible || sharedPopup.closing

                mask: Region { item: sharedPopup }

                // repère de la barre -> repère de cette surface
                readonly property real barOffsetY: Services.Theme.barBottom ? (win.modelData?.height ?? 0) - bar.height : 0

                // Échap ferme le menu (un champ de recherche rempli se vide d'abord)
                Shortcut {
                    sequences: ["Escape"]
                    enabled: Services.PopupManager.visible
                    onActivated: Services.PopupManager.close()
                }

                Item {
                    anchors.fill: parent
                    Components.SharedPopup {
                        id: sharedPopup
                        barOffsetY: popupWin.barOffsetY
                        grabWindows: [bar, popupWin]
                    }
                }
            }

            // --- Info-bulle : surface à part, qui ne capte AUCUN clic ---
            // (mask vide dès la création, jamais basculé : c'est le cas que
            // Quickshell applique de façon fiable, cf. SliderOsd). Démappée
            // par un Timer après le fondu, sans dépendre de l'animation.
            PanelWindow {
                id: tipWin
                screen: win.modelData
                WlrLayershell.namespace: "lumishell-tooltip"
                WlrLayershell.layer: WlrLayer.Top
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                exclusionMode: ExclusionMode.Ignore
                anchors { top: true; bottom: true; left: true; right: true }
                color: "transparent"
                mask: Region {}
                // État impératif, PAS `tooltip.shown || tipHold.running` : avec
                // cette liaison, au masquage elle voyait un instant false||false
                // (le Timer n'était relancé qu'après) -> surface plein écran
                // détruite puis recréée à CHAQUE fin de survol (mesuré 10/12).
                property bool _mapped: false
                visible: _mapped

                Timer { id: tipHold; interval: 200; onTriggered: tipWin._mapped = tooltip.shown }
                Connections {
                    target: tooltip
                    function onShownChanged() {
                        if (tooltip.shown) { tipHold.stop(); tipWin._mapped = true; }
                        else tipHold.restart();
                    }
                }

                Components.BarTooltip {
                    id: tooltip
                    barOffsetY: popupWin.barOffsetY
                }
            }

            Component.onCompleted: {
                Services.Parts.create("modules/osd/ToastWindow.qml", win, { screen: win.modelData });
                Services.Parts.create("modules/osd/SliderOsd.qml", win, { screen: win.modelData });
            }
        }
    }

    IpcHandler {
        target: "popup"
        function state(): string {
            const m = Services.PopupManager;
            return "visible=" + m.visible + " closing=" + m.closing + " anchor=" + m.activeAnchor;
        }
        function close(): void { Services.PopupManager.close(); }
    }

    IpcHandler {
        target: "media"
        function playPause(): void { Services.MediaX.playPause(); }
        function next(): void { Services.MediaX.next(); }
        function previous(): void { Services.MediaX.previous(); }
    }

    // Cycle du profil énergie via l'API native PowerProfiles (Super+P) :
    // évite de lancer powerprofilesctl (Python, ~100-200 ms par appel).
    // Ordre : performance -> équilibré -> éco -> performance ; sans profil
    // performance (machine non compatible) : équilibré <-> éco.
    // Retourne le nouveau profil (affiché par le bind via notify-send).
    IpcHandler {
        target: "power"
        function cycle(): string {
            const cur = Services.BatteryX.activeProfile;
            let next;
            if (cur === "performance") next = "balanced";
            else if (cur === "balanced") next = "power-saver";
            else next = Services.BatteryX.hasPerformanceProfile ? "performance" : "balanced";
            Services.BatteryX.setProfile(next);
            return next;
        }
    }

    // Veille automatique (hypridle) on/off. Retourne l'état obtenu.
    //   qs -p ~/.config/quickshell/bar ipc call idle toggle
    IpcHandler {
        target: "idle"
        function toggle(): string { Services.Idle.toggle(); return Services.Idle.enabled ? "on" : "off"; }
        function enable(): void { Services.Idle.setEnabled(true); }
        function disable(): void { Services.Idle.setEnabled(false); }
        function isEnabled(): bool { return Services.Idle.enabled; }
    }

    // Mises à jour :
    //   qs -p ~/.config/quickshell/bar ipc call updates open    (ouvre le menu)
    //   qs -p ~/.config/quickshell/bar ipc call updates check   (vérifie maintenant)
    IpcHandler {
        target: "updates"
        function open(): void { Services.UpdatesX.openRequested(); }
        function check(): void { Services.UpdatesX.refresh(); }
        function count(): int { return Services.UpdatesX.count; }
        function shell(): string { Services.ShellUpdate.refresh(); return Services.ShellUpdate.status; }
    }

    // fenêtres indépendantes : si l'une est cassée, les autres se chargent quand même
    readonly property var windows: ["lock/Lock", "launcher/Launcher", "launcher/ClipboardLauncher", "launcher/CommandSheet"]

    // lus par shell.qml : une version avec un morceau cassé ne devient pas la copie de secours
    readonly property bool healthy: Services.Parts.broken.length === 0
    readonly property string brokenText: Services.Parts.brokenText

}
