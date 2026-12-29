import QtQuick
import qs.services as Services
// Tuile de la barre : transparente au repos, voile léger au survol,
// teinte d'accent quand son menu est ouvert (active).
// tint = hue au repos ; les modules la passent en warning/danger pour
// signaler une alerte (CPU chaud…), la tuile prend alors cette teinte.
// Sert aussi d'ancre (anchorItem) du Popup : son hue colore le menu.

Rectangle {
    id: root

    property bool hovered: mouseArea.containsMouse
    property bool active: false
    signal clicked()
    Accessible.role: Accessible.Button
    Accessible.name: tip?.title ?? ""

    // Info-bulle de survol : { title: "…", rows: [["Libellé", "valeur"], …] }
    // (null = pas d'info-bulle). Affichée après un court délai de survol.
    property var tip: null
    Timer {
        id: tipDelay
        interval: 450
        onTriggered: if (root.tip) Services.PopupManager.showTip(root)
    }
    Connections {
        target: mouseArea
        function onContainsMouseChanged() {
            if (mouseArea.containsMouse) { tipDelay.restart(); Services.Sounds.hover(); }
            else { tipDelay.stop(); Services.PopupManager.hideTip(root); }
        }
        function onPressed() { tipDelay.stop(); Services.PopupManager.hideTip(root); }
    }
    signal middleClicked()
    // Un cran de molette (120) = un pas de ±1, même au pavé tactile qui
    // envoie une pluie de petits déplacements.
    signal wheelStep(int dir)
    property real _wheelAcc: 0
    function _wheel(delta) {
        if (_wheelAcc * delta < 0) _wheelAcc = 0;
        _wheelAcc += delta;
        while (Math.abs(_wheelAcc) >= 120) {
            const dir = _wheelAcc > 0 ? 1 : -1;
            _wheelAcc -= dir * 120;
            root.wheelStep(dir);
        }
    }

    property color hue: Services.Theme.accent
    property color tint: hue
    readonly property bool _alert: !Qt.colorEqual(tint, hue)
    // Icônes neutres au repos ; l'accent ne marque que l'état actif
    // (menu ouvert). Les alertes (warning/danger) gardent leur couleur.
    readonly property color iconColor: active ? hue : Services.Theme.text

    // Style "state layer" (Material 3 / shells Quickshell modernes) :
    // transparent au repos, voile clair au survol, teinte d'accent
    // seulement quand le menu du module est ouvert ou en alerte.
    // Pas de contour ni d'ombre : la hiérarchie vient de la couleur.
    readonly property color _layer: active || _alert ? tint : Services.Theme.text
    readonly property real _alpha: active ? 0.18
        : _alert ? (hovered ? 0.22 : 0.14)
        : mouseArea.pressed ? 0.12
        : hovered ? 0.07 : 0

    implicitHeight: 30
    radius: Services.Theme.radiusS
    color: Qt.rgba(_layer.r, _layer.g, _layer.b, _alpha)

    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
    // La largeur suit le contenu avec transition (9% -> 10%).
    Behavior on implicitWidth { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: (m) => { Services.Sounds.click(); if (m.button === Qt.MiddleButton) root.middleClicked(); else root.clicked(); }
        onWheel: (w) => root._wheel(w.angleDelta.y)
    }
}
