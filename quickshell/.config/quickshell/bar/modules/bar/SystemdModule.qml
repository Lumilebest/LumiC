import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
// Services systemd en échec (idée Waybar systemd-failed-units) :
// badge rouge avec le nombre, invisible quand tout va bien.
// Clic = liste des unités avec Redémarrer / Journal / Ignorer.
Components.Pill {
    id: root

    readonly property var sd: Services.SystemdFailed
    readonly property bool shown: sd.count > 0

    hue: Services.Theme.danger
    tint: Services.Theme.danger
    active: Services.PopupManager.isOpenFor(root)
    visible: implicitWidth > 1
    implicitWidth: shown ? row.implicitWidth + 18 : 0
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 200 } }
    clip: true

    onClicked: { sd.refresh(); Services.PopupManager.toggleFor(root, panel, Services.Theme.menuM); }

    tip: shown ? ({
        title: sd.count + (sd.count > 1 ? " services en échec" : " service en échec"),
        rows: sd.units.slice(0, 6).map(u => [u.user ? "utilisateur" : "système", u.unit])
    }) : null

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5
        Text { text: "󰒏"; color: Services.Theme.danger; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
        Components.BarBadge { text: root.sd.count; tone: Services.Theme.danger; anchors.verticalCenter: parent.verticalCenter }
    }

    Component {
        id: panel
        Column {
            width: 352
            spacing: 10

            Components.PanelHeader {
                kicker: "Services"
                title: root.sd.count === 0 ? "Tout fonctionne" : root.sd.count + " en échec"
                accentColor: root.sd.count === 0 ? Services.Theme.success : Services.Theme.danger
            }

            Repeater {
                model: root.sd.units
                delegate: Rectangle {
                    id: unitRow
                    required property var modelData
                    width: parent.width
                    height: 74
                    radius: Services.Theme.radius
                    color: Services.Theme.surface

                    Column {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 2
                        Text {
                            text: unitRow.modelData.unit + (unitRow.modelData.user ? "  · utilisateur" : "")
                            color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                            elide: Text.ElideRight; width: parent.width
                        }
                        Text {
                            text: unitRow.modelData.description
                            color: Services.Theme.textDim; font.pixelSize: 11
                            elide: Text.ElideRight; width: parent.width
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 8
                        spacing: 6
                        Repeater {
                            model: [
                                { l: "󰜉  Redémarrer", f: () => root.sd.restart(unitRow.modelData) },
                                { l: "󰦪  Journal", f: () => root.sd.journal(unitRow.modelData) },
                                { l: "󰅖  Ignorer", f: () => root.sd.reset(unitRow.modelData) }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                height: 24; radius: 12
                                width: btnTxt.implicitWidth + 16
                                color: btnMa.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text { id: btnTxt; anchors.centerIn: parent; text: modelData.l; color: Services.Theme.text; font.pixelSize: 11; font.weight: Font.Bold }
                                MouseArea { id: btnMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: modelData.f() }
                            }
                        }
                    }
                }
            }
        }
    }
}
