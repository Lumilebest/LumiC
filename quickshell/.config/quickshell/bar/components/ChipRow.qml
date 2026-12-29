import QtQuick
import qs.services as Services
import qs.ui
// Choix d'un mode parmi quelques-uns.
//   fill (défaut) : une seule piste, la pastille glisse jusqu'au choix
//   fill: false   : puces séparées, à la largeur de leur texte
// model : [{ id, label, icon? }]   current : id sélectionné   picked(id) à la sélection
Item {
    id: root
    property var model: []
    property string current: ""
    property bool fill: true
    property color track: Services.Theme.surface
    signal picked(string id)

    readonly property int _idx: model.findIndex(m => m.id === current)
    readonly property real _cell: (width - 8) / Math.max(1, model.length)

    visible: model.length > 1
    implicitHeight: fill ? 38 : flow.implicitHeight

    Rectangle {
        visible: root.fill
        anchors.fill: parent
        radius: height / 2
        color: root.track
    }
    Rectangle {
        id: pill
        visible: root.fill && root._idx >= 0
        x: 4 + Math.max(0, root._idx) * root._cell; y: 4
        width: root._cell; height: parent.height - 8
        radius: height / 2
        color: Services.Theme.popupAccent
        // la largeur n'est connue qu'après la mise en page : pas de glissade à l'ouverture
        property bool ready: false
        Timer { interval: 80; running: true; onTriggered: pill.ready = true }
        Behavior on x { enabled: pill.ready; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    }

    Flow {
        id: flow
        x: root.fill ? 4 : 0; y: root.fill ? 4 : 0
        width: root.width - 2 * x
        spacing: root.fill ? 0 : 6

        Repeater {
            model: root.model
            delegate: Rectangle {
                id: chip
                required property var modelData
                readonly property bool sel: root.current === modelData.id
                // un rien moins large que la case : l'arrondi ne renvoie pas à la ligne
                width: root.fill ? root._cell - 0.01 : txt.implicitWidth + 22
                height: root.fill ? root.height - 8 : 30
                radius: height / 2
                color: root.fill ? "transparent"
                     : sel ? Services.Theme.popupAccent : area.containsMouse ? Services.Theme.surfaceHi : root.track
                Behavior on color { ColorAnimation { duration: 150 } }
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: modelData.label
                Keys.onSpacePressed: root.picked(modelData.id)
                Keys.onReturnPressed: root.picked(modelData.id)
                border.width: activeFocus ? 2 : 0
                border.color: Services.Theme.text

                Row {
                    id: txt
                    anchors.centerIn: parent
                    spacing: 6
                    readonly property color tone: chip.sel ? Services.Theme.bg : area.containsMouse ? Services.Theme.text : Services.Theme.textDim
                    Text {
                        id: glyph
                        visible: text.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.modelData.icon ?? ""
                        color: txt.tone
                        font.pixelSize: 14
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.fill ? Math.min(implicitWidth, chip.width - 12 - (glyph.visible ? glyph.width + 6 : 0)) : implicitWidth
                        elide: Text.ElideRight
                        text: chip.modelData.label
                        font.pixelSize: 12; font.weight: Font.Bold
                        color: txt.tone
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: Services.Sounds.hover()
                    onClicked: { Services.Sounds.click(); root.picked(chip.modelData.id); }
                }
            }
        }
    }
}
