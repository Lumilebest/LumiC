import QtQuick
import QtQuick.Shapes
import qs.services as Services
// Courbe d'historique : ligne et aire en dégradé. `values` va du plus ancien au plus récent (0..1) ; la courbe
// est calée à droite, donc elle "entre" par la droite tant que l'historique
// n'est pas plein (`capacity` points = pleine largeur).
//
// Rendu GPU via QtQuick.Shapes : chaque nouvelle valeur ne fait que
// recalculer une liste de points (PathPolyline), au lieu de redessiner
// toute l'image en logiciel (Canvas) puis de la renvoyer au GPU.
Item {
    id: root
    property var values: []
    property int capacity: 40
    property color color: Services.Theme.popupAccent
    property real maxValue: 1

    readonly property real _pad: 4
    readonly property var _pts: {
        const v = root.values, w = root.width, h = root.height;
        if (!v || v.length < 2 || w <= 0 || h <= 0) return [];
        const right = w - 4;
        const step = right / Math.max(1, root.capacity - 1);
        const out = [];
        for (let i = 0; i < v.length; i++) {
            const n = Math.max(0, Math.min(1, v[i] / root.maxValue));
            out.push(Qt.point(right - (v.length - 1 - i) * step, h - _pad - n * (h - _pad * 2)));
        }
        return out;
    }
    readonly property bool _has: _pts.length >= 2

    // repère discret à 50 %
    Rectangle {
        y: Math.round(root.height / 2)
        width: parent.width; height: 1
        color: Qt.rgba(1, 1, 1, 0.06)
    }

    Shape {
        anchors.fill: parent
        visible: root._has
        // moteur géométrique par défaut (le CurveRenderer n'affichait pas
        // les PathPolyline sur le pilote Nvidia) + MSAA 4x pour un trait net
        layer.enabled: true
        layer.samples: 4

        // aire, qui s'efface vers le bas
        ShapePath {
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: root.height
                GradientStop { position: 0; color: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.35) }
                GradientStop { position: 1; color: Qt.rgba(root.color.r, root.color.g, root.color.b, 0) }
            }
            PathPolyline {
                path: root._has
                    ? root._pts.concat([Qt.point(root._pts[root._pts.length - 1].x, root.height),
                                        Qt.point(root._pts[0].x, root.height)])
                    : []
            }
        }
        // ligne
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.color
            strokeWidth: 1.5
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathPolyline { path: root._pts }
        }
    }
}
