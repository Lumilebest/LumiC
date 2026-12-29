import QtQuick
import qs.services as Services
import qs.ui
// Bouton-icône (Réglages, Presse-papiers, Power) : même langage que
// Pill (transparent, voile au survol, accent quand actif).
Rectangle {
    id: root

    property string icon: ""
    property bool active: false
    property color hue: Services.Theme.accent
    property color tint: hue
    signal clicked()
    function _activate() { Services.Sounds.click(); root.clicked(); }
    activeFocusOnTab: true
    Keys.onSpacePressed: _activate()
    Keys.onReturnPressed: _activate()
    Keys.onEnterPressed: _activate()
    border.width: activeFocus ? 2 : 0
    border.color: Services.Theme.text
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
        target: ma
        function onContainsMouseChanged() {
            if (ma.containsMouse) { tipDelay.restart(); Services.Sounds.hover(); }
            else { tipDelay.stop(); Services.PopupManager.hideTip(root); }
        }
        function onPressed() { tipDelay.stop(); Services.PopupManager.hideTip(root); }
    }

    readonly property color _layer: active ? tint : Services.Theme.text
    readonly property real _alpha: active ? 0.18 : ma.pressed ? 0.12 : ma.containsMouse ? 0.07 : 0

    implicitWidth: 30
    implicitHeight: 30
    radius: Services.Theme.radiusS
    color: Qt.rgba(_layer.r, _layer.g, _layer.b, _alpha)

    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

    Text {
        anchors.centerIn: parent
        text: root.icon
        font.pixelSize: 14
        color: root.active ? root.tint : Services.Theme.text
        opacity: root.active || ma.containsMouse ? 1 : 0.82
        Behavior on color { ColorAnimation { duration: 140 } }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root._activate()
    }
}
