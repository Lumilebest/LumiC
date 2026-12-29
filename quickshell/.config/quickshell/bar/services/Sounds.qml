pragma Singleton
import QtQuick
import QtMultimedia
import Quickshell

// Sons d'interface (clic, survol, bascule, ouverture/fermeture des menus). Fichiers WAV courts générés
// pour le shell (assets/sounds) : SoundEffect les garde décodés en
// mémoire, latence quasi nulle. Désactivables dans le menu Contrôle
// (Store.uiSounds).
//
// Le survol est limité (hoverGapMs) : balayer la barre à la souris ne
// produit pas une rafale de bips.

Singleton {
    id: root

    readonly property bool enabled: Store.uiSounds
    readonly property real volume: Store.uiSoundVolume
    readonly property int hoverGapMs: 110
    property real _lastHover: 0

    // Le clic est différé d'un tour de boucle : si ce même clic ouvre ou
    // ferme un menu, menuOpen()/menuClose() l'annule et seul le souffle
    // joue (pas deux sons superposés).
    property bool _pendingClick: false
    function click() { if (root.enabled) { root._pendingClick = true; clickDefer.restart(); } }
    Timer { id: clickDefer; interval: 1; onTriggered: if (root._pendingClick) { root._pendingClick = false; clickFx.play(); } }

    // Menus : souffle qui s'ouvre / se referme ; passage direct d'un menu
    // à un autre = souffle d'ouverture plus discret.
    function menuOpen(switching) {
        root._pendingClick = false;
        if (!root.enabled) return;
        openFx.volume = root.volume * (switching ? 0.55 : 1);
        openFx.play();
    }
    function menuClose() {
        root._pendingClick = false;
        if (root.enabled) closeFx.play();
    }
    function toggle() { if (root.enabled) toggleFx.play(); }
    function hover() {
        if (!root.enabled) return;
        const now = Date.now();
        if (now - root._lastHover < root.hoverGapMs) return;
        root._lastHover = now;
        hoverFx.play();
    }

    // Le tout premier play() d'un SoundEffect initialise la sortie audio de
    // QtMultimedia de façon synchrone : ~1 s de gel du fil principal (mesuré
    // 10/12 : 977-1208 ms au premier survol / à la 1re ouverture de menu).
    // warmUp() joue un son muet 3 s après le démarrage pour payer ce coût
    // hors interaction ; les play() suivants coûtent 0 ms.
    function warmUp() { warmTimer.start(); }
    Timer { id: warmTimer; interval: 3000; onTriggered: if (root.enabled) warmFx.play() }
    SoundEffect { id: warmFx; source: "file://" + Quickshell.shellDir + "/assets/sounds/click.wav"; muted: true }

    SoundEffect { id: clickFx; source: "file://" + Quickshell.shellDir + "/assets/sounds/click.wav"; volume: root.volume }
    SoundEffect { id: hoverFx; source: "file://" + Quickshell.shellDir + "/assets/sounds/hover.wav"; volume: root.volume * 0.6 }
    SoundEffect { id: openFx; source: "file://" + Quickshell.shellDir + "/assets/sounds/open.wav"; volume: root.volume }
    SoundEffect { id: closeFx; source: "file://" + Quickshell.shellDir + "/assets/sounds/close.wav"; volume: root.volume }
    SoundEffect { id: toggleFx; source: "file://" + Quickshell.shellDir + "/assets/sounds/toggle.wav"; volume: root.volume }
}
