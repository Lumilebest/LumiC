import QtQuick
import qs.services as Services
import qs.ui
// Info-bulle partagée de la barre : apparaît sous la tuile survolée
// (PopupManager.tipAnchor) et lit son contenu EN DIRECT sur
// tipAnchor.tip, donc les valeurs bougent pendant qu'on la regarde.
// Purement visuelle : hors du mask d'entrée de la fenêtre, elle ne
// capte aucun clic. Bornée à l'écran comme les menus.
Item {
    id: root
    readonly property var mgr: Services.PopupManager
    readonly property Item anchorItem: mgr.tipAnchor
    readonly property var tip: anchorItem ? anchorItem.tip : null
    readonly property bool shown: anchorItem !== null && tip !== null && !mgr.visible

    // garde le dernier contenu pendant le fondu de sortie
    property var _tip: null
    onTipChanged: if (tip) _tip = tip

    readonly property real areaW: parent ? parent.width : 1920
    // tuiles dans la fenêtre de la barre, info-bulle dans celle du popup
    property real barOffsetY: 0
    function _anchorPos() {
        const p = anchorItem.mapToItem(null, 0, 0);
        return Qt.point(p.x, p.y + barOffsetY);
    }

    x: {
        if (!anchorItem) return 0;
        const p = root._anchorPos();
        return Math.max(8, Math.min(areaW - width - 8, p.x + (anchorItem.width - width) / 2));
    }
    // sous la tuile (barre en haut) ou au-dessus (barre en bas)
    y: !anchorItem ? 0
        : Services.Theme.barBottom ? root._anchorPos().y - height - 10
        : root._anchorPos().y + anchorItem.height + 10
    width: Math.max(180, col.implicitWidth + 28)
    height: col.implicitHeight + 22

    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: shown ? 140 : 90; easing.type: Easing.OutCubic } }
    visible: opacity > 0

    // surface sobre : même langage que les îlots (liseré 1px, pas d'ombre dure)
    Rectangle {
        anchors.fill: parent
        radius: Services.Theme.radiusS
        color: Qt.rgba(Services.Theme.bg.r, Services.Theme.bg.g, Services.Theme.bg.b, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.08)
    }

    Column {
        id: col
        x: 14; y: 11
        spacing: 4

        Text {
            visible: text !== ""
            text: root._tip?.title ?? ""
            color: Services.Theme.text
            font.pixelSize: 13; font.weight: Font.Bold
            bottomPadding: 2
        }
        Repeater {
            model: (root._tip?.rows ?? []).length
            delegate: Row {
                required property int index
                readonly property var r: (root._tip?.rows ?? [])[index] ?? ["", ""]
                spacing: 18
                Text {
                    width: labelMetrics.width
                    text: r[0]
                    color: Services.Theme.textDim
                    font.pixelSize: 12
                }
                Text {
                    text: r[1]
                    color: Services.Theme.text
                    font.pixelSize: 12; font.weight: Font.Bold
                }
            }
        }
    }

    // colonne des libellés alignée sur le plus long
    Text { id: labelFont; visible: false; font.pixelSize: 12 }
    FontMetrics {
        id: labelMetrics
        font: labelFont.font
        readonly property real width: (root._tip?.rows ?? []).reduce((w, r) => Math.max(w, Math.ceil(advanceWidth(r[0]))), 0)
    }
}
