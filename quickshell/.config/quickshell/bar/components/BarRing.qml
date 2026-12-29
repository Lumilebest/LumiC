import QtQuick
import QtQuick.Shapes
import qs.services as Services
import qs.ui
// Anneau de la barre : une icône cerclée par sa valeur (0..1), comme la
// pochette du média. Sans animation : la barre ne se redessine qu'au
// changement de valeur.
Item {
    id: root
    property string icon: ""
    property real value: 0
    property color tint: Services.Theme.accent
    property color iconColor: Services.Theme.text
    width: 26; height: 26

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 2; fillColor: "transparent"
            strokeColor: Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, 0.14)
            PathAngleArc { centerX: 13; centerY: 13; radiusX: 12; radiusY: 12; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            strokeWidth: 2; fillColor: "transparent"
            strokeColor: root.tint
            capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: 13; centerY: 13; radiusX: 12; radiusY: 12; startAngle: -90; sweepAngle: 360 * Math.max(0, Math.min(1, root.value)) }
        }
    }
    Text {
        anchors.centerIn: parent
        text: root.icon
        color: root.iconColor
        font.pixelSize: 12
        Behavior on color { ColorAnimation { duration: 180 } }
    }
}
