pragma Singleton
import QtQuick
import Quickshell

// État du popup UNIQUE partagé par toute la bar (une seule fenêtre
// Wayland réelle, SharedPopup.qml, instanciée une fois dans shell.qml).
// anchor.rect n'étant recalculé qu'à l'ouverture (limite de l'API
// Quickshell, pas de glissement animé possible), le changement de
// module actif est instantané — pas de délai artificiel, pas de cycle
// fermeture/réouverture : juste changer les propriétés actives et
// laisser le contenu/la position se mettre à jour au prochain rendu.

Singleton {
    id: root

    property Item activeAnchor: null
    property Component activeComponent: null
    property real activeWidth: 360
    property bool isMediaPanel: false
    // Statique pour les autres panels ; pour le panel son (isMediaPanel),
    // suit en live la pochette du morceau en cours via ce binding.
    property url staticBackgroundImage: ""
    readonly property url activeBackgroundImage: isMediaPanel ? MediaX.artUrl : staticBackgroundImage

    // module disparu pendant que son menu est ouvert (jeu fermé, unité réparée…)
    onActiveAnchorChanged: if (!activeAnchor) close()

    // --- Formes de la matière (components/BarGoo.qml) ---
    // (centre x, centre y, demi-largeur, demi-hauteur), y compté depuis le
    // bord de l'écran où se trouve la barre. Écrites par shell.qml (îlots) et
    // SharedPopup.qml (corps du menu).
    property vector4d islandL: Qt.vector4d(0, 0, 0, 0)
    property vector4d islandC: Qt.vector4d(0, 0, 0, 0)
    property vector4d islandR: Qt.vector4d(0, 0, 0, 0)
    property vector4d drop: Qt.vector4d(0, 0, 0, 0)

    property bool visible: false
    // Vrai pendant le reflux de la goutte (230 ms). DOIT passer à true AVANT
    // visible = false : sinon les liaisons `visible || closing` voient un
    // instant false -> la surface du popup est démappée puis recréée et le
    // contenu du menu reconstruit, juste pour le fondu (mesuré : ~100 ms de
    // gel et un clignotement à chaque fermeture).
    property bool closing: false
    Timer { id: closeHold; interval: 230; onTriggered: root.closing = false }

    // --- Info-bulle de survol (BarTooltip.qml) ---
    // tipAnchor = tuile survolée ; le contenu est lu en direct sur
    // tipAnchor.tip ({ title, rows: [[libellé, valeur], …] }).
    property Item tipAnchor: null
    function showTip(item) { tipAnchor = item; }
    function hideTip(item) { if (tipAnchor === item) tipAnchor = null; }

    // Ouvre le menu d'un autre module ("wifi", "bluetooth") : le module
    // concerné écoute ce signal et s'ouvre lui-même.
    signal menuRequested(string name)

    function openFor(anchorItem, component, width, backgroundImage, isMedia) {
        // son : ouverture, ou bascule directe depuis un autre menu
        if (!visible) Sounds.menuOpen(false);
        else if (activeAnchor !== anchorItem) Sounds.menuOpen(true);
        activeAnchor = anchorItem;
        activeComponent = component;
        activeWidth = width;
        staticBackgroundImage = backgroundImage ?? "";
        isMediaPanel = isMedia ?? false;
        visible = true;
        closeHold.stop();
        closing = false;
    }

    function toggleFor(anchorItem, component, width, backgroundImage, isMedia) {
        if (visible && activeAnchor === anchorItem) {
            close();
        } else {
            openFor(anchorItem, component, width, backgroundImage, isMedia);
        }
    }

    function close() {
        if (!visible) return;
        Sounds.menuClose();
        closing = true;
        closeHold.restart();
        visible = false;
    }

    function isOpenFor(anchorItem) {
        return visible && activeAnchor === anchorItem;
    }
}
