import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
Components.IconButton {
    id: root
    tip: ({ title: "Presse-papiers · Super + V", rows: [] })
    hue: Services.Theme.peach
    icon: "󰆒"
    active: Services.PopupManager.isOpenFor(root)
    onClicked: {
        if (!Services.PopupManager.isOpenFor(root)) Services.Clipboard.refresh();
        Services.PopupManager.toggleFor(root, clipboardPanelComponent, Services.Theme.menuS);
    }

    Component {
        id: clipboardPanelComponent
        Column {
            id: clipPanel
            width: 312
            spacing: 10
            property string query: ""
            readonly property var shown: {
                const q = query.trim().toLowerCase();
                return q ? Services.Clipboard.entries.filter(e => e.preview.toLowerCase().includes(q)) : Services.Clipboard.entries;
            }

            Components.PanelHeader {
                kicker: "Presse-papiers"
                title: Services.Clipboard.entries.length === 0 ? "Vide"
                     : Services.Clipboard.entries.length + (Services.Clipboard.entries.length > 1 ? " éléments" : " élément")
                Components.SoftButton {
                    id: clearAll
                    visible: Services.Clipboard.entries.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    // effacer tout l'historique étant irréversible, un premier
                    // clic demande juste confirmation (3s) avant d'agir
                    property bool armed: false
                    property double armedAt: 0   // un double-clic ne vaut pas confirmation
                    label: armed ? "Confirmer ?" : "Tout effacer"
                    tone: Services.Theme.danger
                    filled: armed
                    Timer { id: clearDisarm; interval: 3000; onTriggered: clearAll.armed = false }
                    onActivated: {
                        if (armed) {
                            if (Date.now() - armedAt < 500) return;
                            Services.Clipboard.clearAll();
                            armed = false;
                            clearDisarm.stop();
                        } else {
                            armed = true;
                            armedAt = Date.now();
                            clearDisarm.restart();
                        }
                    }
                }
            }

            Components.HintBanner {
                visible: Services.SystemStats.lacks("cliphist") || Services.SystemStats.lacks("wl-paste")
                critical: true
                title: "cliphist ou wl-clipboard manquant"
                text: "L'historique du presse-papiers ne peut pas fonctionner :"
                command: "sudo pacman -S cliphist wl-clipboard"
            }
            Components.HintBanner {
                visible: !Services.SystemStats.lacks("cliphist") && !Services.SystemStats.lacks("wl-paste") && Services.SystemStats.svcDown("cliphist-watch")
                title: "L'historique n'est pas alimenté"
                text: "wl-paste ne surveille pas le presse-papiers : rien n'est enregistré. Lance-le (il est normalement démarré par hyprland.lua) :"
                command: "wl-paste --type text --watch cliphist store & wl-paste --type image --watch cliphist store &"
            }
            Components.HintBanner {
                visible: !Services.Clipboard.available
                title: "cliphist a renvoyé une erreur"
                text: "La base de l'historique est peut-être corrompue. Vérifie :"
                command: "cliphist list | head"
            }

            Components.SearchField {
                visible: Services.Clipboard.entries.length > 0
                width: parent.width
                placeholder: "Filtrer… (« image » pour les images)"
                onEdited: t => clipPanel.query = t.trim().toLowerCase() === "image" ? "[[ binary data" : t
            }

            Text {
                visible: Services.Clipboard.available && clipPanel.shown.length === 0
                text: Services.Clipboard.entries.length === 0 ? "Historique vide" : "Aucun résultat"
                color: Services.Theme.textDim
                font.pixelSize: 12
            }

            // ListView : seules les lignes visibles existent (des centaines
            // d'entrées, et une miniature à décoder par image)
            ListView {
                id: list
                width: parent.width
                height: Math.min(Math.max(0, count * 46 - 4), 364)   // 8 lignes entières
                model: clipPanel.shown
                spacing: 4
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    id: entry
                    required property var modelData
                    width: ListView.view.width
                    height: 42
                    radius: Services.Theme.radiusS
                    color: entryArea.containsMouse || delArea.containsMouse ? Services.Theme.bgAlt : Services.Theme.surface
                    Behavior on color { ColorAnimation { duration: 120 } }

                    MouseArea {
                        id: entryArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Services.Clipboard.copyEntry(entry.modelData.id); Services.PopupManager.close(); }
                    }
                    Components.ClipPreview {
                        anchors.left: parent.left; anchors.leftMargin: 10
                        anchors.right: del.left; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        entry: parent.modelData
                    }
                    Text {
                        id: del
                        anchors.right: parent.right; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰅖"
                        color: Services.Theme.danger
                        font.pixelSize: 14
                        opacity: entryArea.containsMouse || delArea.containsMouse ? 1 : 0
                        MouseArea {
                            id: delArea
                            hoverEnabled: true
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.Clipboard.deleteEntry(entry.modelData.fullLine)
                        }
                    }
                }
            }
        }
    }
}
