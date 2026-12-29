import QtQuick
import Quickshell.Io
import qs.services as Services
import qs.ui
// Bandeau de diagnostic : signale quelque chose d'anormal et indique
// quoi faire. `command` (optionnel) s'affiche dans un cadre et se copie
// d'un clic (wl-copy) pour le coller dans un terminal.
// À rendre visible/invisible avec `visible:` par l'appelant.
Rectangle {
    id: root
    property string title: ""
    property string text: ""
    property string command: ""
    // convertie sur Bazzite ; une couche rpm-ostree n'existe qu'après redémarrage
    readonly property string shownCommand: Services.Distro.command(command)
    readonly property bool needsReboot: shownCommand !== command && shownCommand.indexOf("rpm-ostree") >= 0
    property bool critical: false      // rouge au lieu d'orange

    readonly property color tone: critical ? Services.Theme.danger : Services.Theme.warning
    property bool copied: false

    width: parent ? parent.width : 300
    height: body.implicitHeight + 24
    radius: Services.Theme.radius
    color: Services.Theme.surface

    Process {
        id: copyProc
        command: ["wl-copy", root.shownCommand]
        onExited: code => { root.copied = code === 0; if (root.copied) copiedTimer.restart(); }
    }
    Timer { id: copiedTimer; interval: 1600; onTriggered: root.copied = false }

    Row {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 10

        IconBadge {
            id: icon
            icon: root.critical ? "󰀧" : "󰀦"
            tone: root.tone
        }

        Column {
            width: parent.width - icon.width - 10
            spacing: 4

            Text {
                text: root.title
                color: Services.Theme.text
                font.pixelSize: 13
                font.weight: Font.Bold
                wrapMode: Text.Wrap
                width: parent.width
            }
            Text {
                visible: text.length > 0
                text: root.text + (root.needsReboot ? (root.text.length > 0 ? " " : "") + "(puis redémarre)" : "")
                color: Services.Theme.text
                font.pixelSize: 12
                wrapMode: Text.Wrap
                width: parent.width
            }

            Rectangle {
                visible: root.command.length > 0
                width: parent.width
                height: cmdText.implicitHeight + 16
                radius: Services.Theme.radiusS
                color: Qt.rgba(0, 0, 0, 0.28)

                Text {
                    id: cmdText
                    anchors.left: parent.left
                    anchors.right: copyLabel.left
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    text: root.shownCommand
                    color: Services.Theme.text
                    font.family: "monospace"
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }
                Text {
                    id: copyLabel
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.copied ? "Copié ✓" : "Copier"
                    color: root.copied ? Services.Theme.accent : Services.Theme.textDim
                    font.pixelSize: 11
                    font.weight: Font.Bold
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        copyProc.running = false;
                        copyProc.running = true;
                    }
                }
            }
        }
    }
}
