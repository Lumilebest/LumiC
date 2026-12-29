import QtQuick
import QtQuick.Shapes
import Quickshell.Widgets
import qs.components as Components
import qs.services as Services
import qs.ui
// Lecture en cours, affichée dans le bouton central (voir ClockModule) :
// simple contenu, sans clic ni survol propres. N'apparaît que si un lecteur
// MPRIS joue un titre ; en pause, l'horloge reprend toute la place.
// La progression cercle la pochette.
Item {
    id: root

    property color hue: Services.Theme.accent
    property bool active: false      // menu ouvert : le fond du bouton est teinté
    readonly property var m: Services.MediaX
    readonly property bool shown: m.title.length > 0 && m.playing

    visible: shown
    // pas d'animation ici : c'est le bouton qui s'élargit en douceur
    implicitWidth: row.implicitWidth
    implicitHeight: 30
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    // la position MPRIS n'émet pas de signal en continu : on la relit
    Timer {
        interval: 1000
        repeat: true
        running: root.shown
        onTriggered: root.m.player?.positionChanged()
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 9

        // pochette ronde cerclée par la progression du titre
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 30; height: 30

            Shape {
                anchors.fill: parent
                visible: root.m.length > 0
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: 2; fillColor: "transparent"
                    strokeColor: Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, 0.12)
                    PathAngleArc { centerX: 15; centerY: 15; radiusX: 14; radiusY: 14; startAngle: 0; sweepAngle: 360 }
                }
                // pas d'animation : une interpolation continue redessinerait
                // la barre en permanence pendant la lecture
                ShapePath {
                    strokeWidth: 2; fillColor: "transparent"
                    strokeColor: root.hue
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: 15; centerY: 15; radiusX: 14; radiusY: 14; startAngle: -90
                        sweepAngle: 360 * Math.max(0, Math.min(1, root.m.position / Math.max(1, root.m.length)))
                    }
                }
            }

            ClippingRectangle {
                anchors.centerIn: parent
                width: 22; height: 22; radius: 11
                color: Qt.rgba(root.hue.r, root.hue.g, root.hue.b, 0.18)
                Image {
                    id: art
                    anchors.fill: parent
                    source: root.m.artUrl
                    sourceSize: Qt.size(64, 64)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    opacity: root.m.playing ? 1 : 0.45
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }
                // sans pochette : note ; en pause : symbole lecture
                Text {
                    anchors.centerIn: parent
                    visible: art.status !== Image.Ready || !root.m.playing
                    text: root.m.playing ? "󰎈" : "󰐊"
                    color: art.status === Image.Ready ? "white" : root.hue
                    font.pixelSize: 13
                }
            }
        }

        // titre au-dessus, artiste en dessous
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(Math.max(probe.implicitWidth, artist.implicitWidth), 190)
            spacing: -1

            Text { id: probe; visible: false; text: root.m.title; font.pixelSize: 12; font.weight: Font.Bold }

            Components.Marquee {
                width: parent.width
                text: root.m.title
                textColor: root.m.playing ? Services.Theme.text : Services.Theme.textDim
                // fond réel : la matière, légèrement teintée (gloss de goo.frag)
                fadeColor: Qt.tint(Services.Theme.bg, Qt.rgba(root.hue.r, root.hue.g, root.hue.b, root.active ? 0.22 : 0.045))
                pixelSize: 12
                fontWeight: Font.Bold
            }
            Text {
                id: artist
                visible: text.length > 0
                width: parent.width
                text: root.m.artist
                color: Services.Theme.textDim
                elide: Text.ElideRight
                font.pixelSize: 11; font.weight: Font.Medium
            }
        }
    }
}
