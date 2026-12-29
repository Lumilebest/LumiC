import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.Hyprland
import qs.services as Services
// Popup UNIQUE, partagé par tous les modules de la bar — implémenté
// comme un Item NORMAL à l'intérieur de la même surface Wayland que
// la barre (voir shell.qml), pas comme un PopupWindow séparé.
//
// Pourquoi : PopupWindow positionne via xdg-positioner, et la doc
// officielle Quickshell est explicite — "The popup's position
// relative to its parent window is only calculated when it is
// initially shown... popups anchors will not automatically follow
// the item if its position changes." Animer anchor.rect ne produit
// donc jamais un vrai glissement fiable (vibration, mouvement
// tronqué, confirmé par test direct). Un Item interne à la fenêtre de
// la barre, en revanche, anime x/y/width/height comme n'importe quel
// élément QML — sans aucune limitation de protocole.

Item {
    id: root

    readonly property var mgr: Services.PopupManager
    readonly property Item anchorItem: mgr.activeAnchor
    // Le popup vit dans sa propre surface (voir shell.qml) : les tuiles de
    // la barre sont dans une autre fenêtre. barOffsetY convertit leurs
    // coordonnées (fenêtre de la barre) vers celles de cette surface.
    property real barOffsetY: 0
    // fenêtres incluses dans le focus grab : barre + popup (cliquer une
    // autre tuile de la barre bascule de menu sans tout fermer)
    property var grabWindows: []
    readonly property bool closing: _closing
    function _anchorPos() {
        const p = anchorItem.mapToItem(null, 0, 0);
        return Qt.point(p.x, p.y + barOffsetY);
    }

    // Limites = la fenêtre de la barre elle-même (pleine largeur/hauteur
    // de SON écran). `Screen.width/height` pouvait renvoyer la taille d'un
    // autre écran (ex. 3440x1440 alors que la barre est sur un 1920x1080)
    // -> menus qui sortaient à droite ou en bas de l'écran.
    readonly property real areaW: root.parent ? root.parent.width : 1920
    readonly property real areaH: root.parent ? root.parent.height : 1080
    readonly property bool fromBottom: Services.Theme.barBottom
    // bord de l'ancre côté menu : haut de la tuile si la barre est en bas
    // (le menu s'ouvre vers le haut), bas de la tuile sinon
    readonly property real anchorEdgeY: {
        if (!anchorItem) return 0;
        const p = root._anchorPos();
        return fromBottom ? p.y : p.y + anchorItem.height;
    }
    // écart tuile -> contenu du menu (la matière, elle, est continue)
    readonly property int gap: 15
    // hauteur de la fenêtre de la barre : au-delà, la matière est dessinée ici
    readonly property int barH: 48
    readonly property real maxHeight: Math.max(120, fromBottom ? anchorEdgeY - gap - 12 : areaH - anchorEdgeY - gap - 12)
    // largeur demandée par le module, jamais plus large que l'écran
    readonly property real popW: Math.min(mgr.activeWidth, areaW - 16)
    // hauteur = contenu réel + marges (14 haut, 20 bas : laisse voir
    // l'ombre dure des tuiles du bas), bornée à l'écran (sinon défilement)
    readonly property real resolvedHeight: Math.ceil(Math.min(Math.max(contentLoader.item?.implicitHeight ?? 200, 80) + 34, maxHeight))

    // Position cible : centrée sous anchorItem, convertie en coordonnées
    // GLOBALES de la fenêtre (mapToItem depuis anchorItem vers ce Item,
    // qui partage la même fenêtre racine). Bornée aux limites d'écran
    // pour ne jamais déborder.
    //
    // Deux accroches, pour un contour sans cran :
    //  - près d'un bord de l'écran, le menu s'y colle (pas de fine bande de
    //    fond d'écran entre les deux) ;
    //  - si son bord tombe juste à l'intérieur de celui de l'îlot, il s'aligne
    //    dessus (décalé, ou élargi s'il est déjà tenu de l'autre côté).
    readonly property int snap: 48
    readonly property point targetSpan: {   // (gauche, droite)
        if (!anchorItem) return Qt.point(0, 0);
        const cx = root._anchorPos().x + anchorItem.width / 2;
        let l = cx - root.popW / 2, r = l + root.popW, heldL = false, heldR = false;
        if (r > areaW - 24) { r = areaW; l = r - popW; heldR = true; }
        else if (l < 24) { l = 0; r = popW; heldL = true; }
        const isl = root._islandAt(cx);
        if (isl) {
            const dr = isl.x + isl.z - r;
            if (!heldR && dr > 0 && dr < snap) { r += dr; if (!heldL) l += dr; heldR = true; }
            const dl = l - (isl.x - isl.z);
            if (!heldL && dl > 0 && dl < snap) { l -= dl; if (!heldR) r -= dl; }
        }
        return Qt.point(Math.round(l), Math.round(r));   // pixel entier : sinon texte flou
    }
    function _islandAt(x) {
        return [mgr.islandL, mgr.islandC, mgr.islandR].find(b => Math.abs(x - b.x) <= b.z);
    }
    readonly property real targetX: targetSpan.x
    readonly property real targetY: {
        if (!anchorItem) return 0;
        return Math.round(fromBottom ? anchorEdgeY - gap - resolvedHeight : anchorEdgeY + gap);
    }


    // x/y/width/height de root PILOTENT LE MASK (voir shell.qml, Region {
    // item: sharedPopup }) et ne doivent JAMAIS être animés : le recalcul
    // du mask Wayland ne suit pas fiablement une Behavior en cours de vol
    // (la doc Quickshell le dit explicitement : "In some cases the region
    // does not update automatically"). Résultat observé : un clic sur une
    // option qui fait varier implicitHeight (repeater, toggle...) relance
    // l'anim de height, et pendant ces ~340ms le mask est désynchronisé —
    // le clic tombe hors zone, part vers le bureau, et HyprlandFocusGrab
    // interprète ça comme un clic extérieur et ferme tout le popup.
    // La géométrie "hitbox" (root) est donc instantanée et toujours au
    // moins aussi grande que le contenu ; seule la card visuelle (plus
    // bas) continue d'animer en douceur à l'intérieur de cette zone fixe.
    x: targetX
    y: targetY
    width: mgr.visible ? targetSpan.y - targetSpan.x : 0
    height: mgr.visible ? resolvedHeight : 0
    visible: anchorItem !== null
    // x/y peuvent rester animés sans risque : contrairement à
    // width/height (voir card plus bas), un décalage de position du
    // mask pendant l'anim laisse juste un clic tomber quelques px à
    // côté au pire moment, pas systématiquement hors zone.

    // --- Géométrie VISIBLE de la card (coordonnées de la fenêtre) ---
    // root (hitbox + mask Wayland) est toujours placé instantanément à sa
    // position/taille finale. La card visible, elle, suit avec une
    // animation EXPLICITE : à l'ouverture elle apparaît directement à la
    // bonne place/taille ; en passant d'un module à l'autre (ou quand le
    // contenu change de hauteur) elle glisse/redimensionne en douceur.
    // Avant : des Behavior activés/désactivés par un drapeau — quand le
    // drapeau basculait en pleine animation, la card restait figée sur
    // une valeur intermédiaire (menu coupé, ou décalé hors écran).
    property real visX: 0
    property real visY: 0
    property real visW: 0
    property real visH: 0
    property bool _shown: false
    // naissance dans la barre : centre et largeur (gardés si le module disparaît)
    property real ancX: 0
    property real ancW: 40

    // Écoulement : 0 = goutte rentrée dans la barre, 1 = menu formé. Elle
    // descend d'abord (pourH) puis s'étale (pourW).
    property real pourH: 0
    property real pourW: 0
    ParallelAnimation {
        id: pourIn
        NumberAnimation { target: root; property: "pourH"; to: 1; duration: 300; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "pourW"; to: 1; duration: 300; easing.type: Easing.OutQuad }   // pas plus vif : barre et menu sont deux fenêtres, un départ brusque montre leur image d'écart
    }
    ParallelAnimation {
        id: pourOut
        NumberAnimation { target: root; property: "pourW"; to: 0; duration: 170; easing.type: Easing.InCubic }
        NumberAnimation { target: root; property: "pourH"; to: 0; duration: 210; easing.type: Easing.InCubic }
    }
    Connections {
        target: root.mgr
        function onVisibleChanged() {
            if (root.mgr.visible) { pourOut.stop(); pourIn.restart(); }
            else { pourIn.stop(); pourOut.restart(); }
        }
    }

    // D'où sort le menu : 85 % de sa largeur, sans sortir ni de l'îlot ni du menu, et le
    // plus centré possible sur la tuile. Renvoie (centre, largeur).
    function _originFor() {
        const x = root._anchorPos().x + anchorItem.width / 2;
        const isl = root._islandAt(x);
        const lo = Math.max(root.x + 24, isl ? isl.x - isl.z + 12 : 0);
        const hi = Math.min(root.x + root.width - 24, isl ? isl.x + isl.z - 12 : root.areaW);
        const w = Math.max(28, Math.min(hi - lo, root.width * 0.85));
        return Qt.point(Math.max(lo + w / 2, Math.min(hi - w / 2, x)), w);
    }

    function _sync() {
        if (!mgr.visible || root.width <= 0 || root.height <= 0) return;
        const nk = anchorItem ? root._originFor() : Qt.point(root.ancX, root.ancW);
        const ax = nk.x;
        const aw = nk.y;
        if (!root._shown || root.visW <= 0) {
            geoAnim.stop();
            root.ancX = ax; root.ancW = aw;
            root.visX = root.x; root.visY = root.y;
            root.visW = root.width; root.visH = root.height;
            root._shown = true;
            return;
        }
        if (root.visX === root.x && root.visY === root.y && root.visW === root.width && root.visH === root.height && root.ancX === ax && root.ancW === aw) return;
        geoAnim.stop();
        animX.to = root.x; animY.to = root.y; animW.to = root.width; animH.to = root.height;
        animAX.to = ax; animAW.to = aw;
        geoAnim.start();
    }
    onAnchorItemChanged: Qt.callLater(root._sync)
    onXChanged: Qt.callLater(root._sync)
    onYChanged: Qt.callLater(root._sync)
    onWidthChanged: Qt.callLater(root._sync)
    onHeightChanged: Qt.callLater(root._sync)

    ParallelAnimation {
        id: geoAnim
        NumberAnimation { id: animX; target: root; property: "visX"; duration: 300; easing.type: Easing.OutExpo }
        NumberAnimation { id: animY; target: root; property: "visY"; duration: 300; easing.type: Easing.OutExpo }
        NumberAnimation { id: animW; target: root; property: "visW"; duration: 300; easing.type: Easing.OutExpo }
        NumberAnimation { id: animH; target: root; property: "visH"; duration: 300; easing.type: Easing.OutExpo }
        NumberAnimation { id: animAX; target: root; property: "ancX"; duration: 460; easing.type: Easing.OutCubic }
        NumberAnimation { id: animAW; target: root; property: "ancW"; duration: 460; easing.type: Easing.OutCubic }
    }


    // garde le contenu chargé pendant l'animation de fermeture
    // (état porté par PopupManager.closing, levé AVANT visible = false)
    readonly property bool _closing: mgr.closing
    // fin du fondu de sortie : la prochaine ouverture repartira "à neuf"
    // (apparition directe à sa place, sans glisser depuis l'ancienne)
    Connections {
        target: mgr
        function onClosingChanged() {
            if (!mgr.closing && !mgr.visible) { geoAnim.stop(); root._shown = false; }
        }
        function onVisibleChanged() {
            if (mgr.visible) Qt.callLater(root._sync);
        }
    }

    // Le grab doit s'activer APRÈS que la fenêtre popup soit vraiment
    // mappée côté compositeur (voir README : "HyprlandFocusGrab
    // inactif" — un binding direct sur mgr.visible arrivait trop tôt,
    // le grab ne se posait pas, et plus aucun clic extérieur ne
    // fermait le popup). D'où ce court délai de 30ms avant activation
    // au lieu d'un binding réactif immédiat.
    Timer {
        id: grabActivateTimer
        interval: 30
        onTriggered: focusGrab.active = true
    }
    Connections {
        target: mgr
        function onVisibleChanged() {
            if (mgr.visible) {
                grabActivateTimer.restart();
            } else {
                grabActivateTimer.stop();
                focusGrab.active = false;
            }
        }
    }

    HyprlandFocusGrab {
        id: focusGrab
        windows: root.grabWindows
        onCleared: {
            if (mgr.visible) Services.PopupManager.close();
        }
    }

    // Corps du menu : un seul bloc, de la barre jusqu'en bas, aussi large en
    // haut qu'en bas. Il commence hors écran pour que ses coins hauts ne se
    // voient jamais, même quand le menu est plus large que son îlot.
    // cardTop : distance du bord de l'écran au menu.
    readonly property real cardTop: fromBottom ? areaH - visY - visH : visY
    readonly property real _ph: Math.max(0, pourH)
    readonly property real _pw: Math.max(0, pourW)
    readonly property bool _wet: _ph > 0.001 && visW > 0
    Binding {
        target: root.mgr; property: "drop"
        value: {
            if (!root._wet) return Qt.vector4d(0, 0, 0, 0);
            // collé à un bord de l'écran : le corps le dépasse, ses coins disparaissent
            const l = root.visX - 40 * Math.max(0, Math.min(1, 1 - root.visX / 24));
            const right = root.visX + root.visW;
            const r = right + 40 * Math.max(0, Math.min(1, 1 - (root.areaW - right) / 24));
            const w0 = root.ancW / 2, cx = (l + r) / 2;
            const top = -40, bottom = 36 + (root.cardTop + root.visH - 36) * root._ph;
            return Qt.vector4d(root.ancX + (cx - root.ancX) * Math.min(1, root._pw),
                               (top + bottom) / 2,
                               w0 + ((r - l) / 2 - w0) * root._pw,
                               (bottom - top) / 2);
        }
    }
    BarGoo {
        readonly property real pad: 56
        shadow: 0.26
        x: root.visX - root.x - pad
        width: root.visW + pad * 2
        height: Math.max(1, root.cardTop + root.visH + 30 - root.barH)
        y: (root.fromBottom ? root.areaH - root.barH - height : root.barH) - root.y
        off: Qt.point(root.visX - pad, root.barH)
    }

    ClippingRectangle {
        id: card
        // Détachée de root.width/height (hitbox fixe non-animée, voir
        // plus haut) : la card anime sa propre géométrie en douceur,
        // ancrée en haut-gauche de la hitbox qui, elle, couvre déjà la
        // zone finale instantanément.
        // positionnée en coordonnées fenêtre via visX/visY (voir _sync) ;
        // à la fermeture, vis* ne bougent plus : la card garde sa place
        // et sa taille pendant le fondu, pendant que root (mask) passe à 0
        x: root.visX - root.x
        y: root.visY - root.y
        width: root.visW
        height: root.visH
        radius: Services.Theme.radius
        // fond dessiné par la goutte (BarGoo) ; ici, seulement la découpe
        color: "transparent"

        // La plupart des panels n'ont pas d'image de fond (seul le
        // panel Son en a une, via la pochette média) : le crossfade +
        // double flou MultiEffect ne sont donc nécessaires que dans ce
        // cas précis. Un Loader les instancie seulement quand une image
        // existe réellement, au lieu de garder deux shaders de flou
        // alloués et actifs en permanence derrière chaque popup, même
        // les plus simples (CPU, RAM, Wi-Fi...) qui n'en ont jamais besoin.
        readonly property bool hasBgImage: root.mgr.activeBackgroundImage.toString().length > 0

        Loader {
            id: bgLoader
            anchors.fill: parent
            active: card.hasBgImage
            opacity: 0.14   // la pochette se devine dans la matière
            sourceComponent: bgComponent
            // fondue vers la barre : sinon son bord haut dessine une carte
            layer.enabled: card.hasBgImage
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                maskEnabled: true
                maskSource: bgFade
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }
        Rectangle {
            id: bgFade
            anchors.fill: parent
            visible: false
            layer.enabled: card.hasBgImage
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.45; color: "white" }
            }
        }

        Component {
            id: bgComponent
            Item {
                anchors.fill: parent

                property bool bgShowA: true
                Connections {
                    target: root.mgr
                    function onActiveBackgroundImageChanged() {
                        const url = root.mgr.activeBackgroundImage;
                        if (bgShowA) { bgSourceB.source = url; bgShowA = false; }
                        else { bgSourceA.source = url; bgShowA = true; }
                    }
                }
                Component.onCompleted: {
                    bgSourceA.source = root.mgr.activeBackgroundImage;
                }

                Image {
                    id: bgSourceA
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(Math.max(1, root.popW), Math.max(1, root.resolvedHeight))   // ni animé, ni remis à 0 à la fermeture : pas de re-décodage
                    visible: false
                    asynchronous: true
                    cache: false
                    opacity: parent.bgShowA ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                }
                Image {
                    id: bgSourceB
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(Math.max(1, root.popW), Math.max(1, root.resolvedHeight))   // ni animé, ni remis à 0 à la fermeture : pas de re-décodage
                    visible: false
                    asynchronous: true
                    cache: false
                    opacity: parent.bgShowA ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                }
                MultiEffect {
                    anchors.fill: bgSourceA
                    source: bgSourceA
                    visible: bgSourceA.opacity > 0
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 0.4
                    blurMax: 32
                    blurMultiplier: 1.1
                    brightness: -0.15
                    saturation: 0.05
                    opacity: bgSourceA.opacity
                }
                MultiEffect {
                    anchors.fill: bgSourceB
                    source: bgSourceB
                    visible: bgSourceB.opacity > 0
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 0.4
                    blurMax: 32
                    blurMultiplier: 1.1
                    brightness: -0.15
                    saturation: 0.05
                    opacity: bgSourceB.opacity
                }
            }
        }

        // le contenu n'apparaît qu'une fois la goutte presque étalée
        opacity: Math.max(0, Math.min(1, (Math.min(root.pourW, root.pourH) - 0.9) / 0.1))

        Flickable {
            id: scrollArea
            anchors.fill: parent
            anchors.margins: 14
            anchors.bottomMargin: 20
            contentWidth: width
            contentHeight: Math.max(height, contentLoader.item?.implicitHeight ?? 0)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick

            Loader {
                id: contentLoader
                width: scrollArea.width
                height: Math.max(scrollArea.height, item?.implicitHeight ?? 0)
                sourceComponent: root.mgr.activeComponent
                active: root.mgr.visible || root._closing
                onLoaded: {
                    if (item) item.width = Qt.binding(() => contentLoader.width);
                    contentIn.restart();
                }
                // le contenu apparaît en fondu + légère montée (sans toucher
                // à la géométrie : le masque Wayland reste exact)
                opacity: 0
                NumberAnimation {
                    id: contentIn
                    target: contentLoader
                    property: "opacity"
                    from: 0; to: 1
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }

            ScrollBar.vertical: ScrollBar {
                policy: scrollArea.contentHeight > scrollArea.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                width: 4
                contentItem: Rectangle {
                    radius: 2
                    color: Services.Theme.popupAccent
                    opacity: parent.pressed ? 0.8 : 0.4
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                }
                background: Item {}
            }
        }
    }
}
