import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services as Services
import qs.components as Components
import qs.ui
// Sélecteur de presse-papiers natif (remplace "cliphist list | rofi
// -dmenu | cliphist decode | wl-copy"). Réutilise le service
// Services.Clipboard déjà utilisé par ClipboardModule dans la barre —
// mêmes données, juste une autre façon d'y accéder (recherche +
// clavier, en plein écran) via Super+V.
//
// Ouverture : qs ipc call clipboard toggle   (bind Super+V)

Scope {
    id: root

    property bool visible: false
    // Écran actif au moment de l'ouverture : l'overlay n'apparaît que là.
    property string targetScreen: ""
    function pickScreen() {
        const m = Hyprland.focusedMonitor;
        const first = Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "";
        root.targetScreen = (m && m.name) ? m.name : first;
    }
    property string query: ""
    property int selectedIndex: 0
    // Émis quand la sélection bouge au CLAVIER : voir Launcher.qml
    signal selectionMoved()

    // la liste raccourcit après une suppression : la sélection reste dedans
    onFilteredChanged: selectedIndex = Math.max(0, Math.min(selectedIndex, filtered.length - 1))
    readonly property var filtered: {
        let q = root.query.trim().toLowerCase();
        if (q === "image") q = "[[ binary data";   // comme ClipboardModule
        const entries = Services.Clipboard.entries;
        if (!q) return entries;
        return entries.filter(e => (e.preview ?? "").toLowerCase().includes(q));
    }

    // Voir Launcher.qml : le survol ne change la sélection que si la
    // souris bouge réellement (pas quand la liste apparaît sous un curseur
    // immobile), pour garder le premier résultat sélectionné.
    property real lastMouseX: -1
    property real lastMouseY: -1
    function hoverSelect(area, mouse, idx) {
        const p = area.mapToItem(null, mouse.x, mouse.y);
        const first = root.lastMouseX < 0;
        const moved = p.x !== root.lastMouseX || p.y !== root.lastMouseY;
        root.lastMouseX = p.x;
        root.lastMouseY = p.y;
        if (!first && moved) root.selectedIndex = idx;
    }

    function open() {
        root.query = "";
        root.selectedIndex = 0;
        root.lastMouseX = -1;
        root.lastMouseY = -1;
        Services.Clipboard.refresh();
        root.pickScreen();
        // un seul menu à la fois : ferme celui de la barre et le lanceur
        Services.PopupManager.close();
        Services.PopupManager.menuRequested("clipboard");
        root.visible = true;
    }
    // Recherche vidée à la fermeture (fenêtre déjà masquée) : plus de texte
    // résiduel visible à la réouverture. Voir Launcher.qml.
    function close() {
        root.visible = false;
        root.query = "";
        root.selectedIndex = 0;
    }
    function toggle() {
        if (root.visible) root.close(); else root.open();
    }

    function moveSelection(delta) {
        const n = root.filtered.length;
        if (n === 0) return;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
        root.selectionMoved();
    }

    function activateSelected() {
        const entry = root.filtered[root.selectedIndex];
        if (entry) {
            Services.Clipboard.copyEntry(entry.id);
            root.close();
        }
    }

    Connections {
        target: Services.PopupManager
        function onMenuRequested(name) { if (name === "launcher" && root.visible) root.close(); }
    }
    // écran débranché pendant l'ouverture : la fenêtre a disparu avec lui
    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root.visible && !Quickshell.screens.some(s => s.name === root.targetScreen)) root.close();
        }
    }

    IpcHandler {
        target: "clipboard"
        function toggle(): void { root.toggle(); }
        function open(): void { root.open(); }
        function close(): void { root.close(); }
    }

    Variants {
        model: Quickshell.screens

        Components.OverlayFrame {
            id: frame
            property var modelData
            screen: modelData
            visible: root.visible && modelData.name === root.targetScreen
            namespaceId: "lumishell-clipboard"
            cardWidth: 480
            cardMaxHeight: 457   // liste pleine (360) + recherche, espacements et marges
            onDismissed: root.close()
            onShown: if (loadedItem) loadedItem.resetOnShow()

            content: Item {
                property alias focusTarget: input
                function resetOnShow() { input.text = root.query; } // repart vide (reset par root.open())
                implicitHeight: col.height

                // Le champ suit root.query : un reset le vide immédiatement.
                Connections {
                    target: root
                    function onQueryChanged() {
                        if (input.text !== root.query) input.text = root.query;
                    }
                }

                Column {
                    id: col
                    width: parent.width
                    spacing: 10

                    Row {
                        id: searchRow
                        width: parent.width
                        height: 44
                        spacing: 10

                        Text {
                            text: "󰆒"
                            color: Services.Theme.textDim
                            font.pixelSize: 18
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Components.SearchOverlayKeys {
                            id: overlayKeys
                            onMoveSelection: delta => root.moveSelection(delta)
                            onActivateSelected: root.activateSelected()
                            onCloseRequested: root.close()
                        }

                        TextInput {
                            id: input
                            width: parent.width - 80
                            height: parent.height
                            verticalAlignment: TextInput.AlignVCenter
                            color: Services.Theme.text
                            font.pixelSize: 16
                            font.family: Services.Theme.fontFamily
                            selectByMouse: true
                            clip: true
                            focus: root.visible

                            onTextChanged: {
                                if (root.query !== text) {
                                    root.query = text;
                                    root.selectedIndex = 0;
                                }
                            }

                            Text {
                                visible: input.text.length === 0
                                text: "Filtrer le presse-papiers…"
                                color: Services.Theme.textDim
                                font.pixelSize: 16
                                font.family: Services.Theme.fontFamily
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Keys.onPressed: event => overlayKeys.handle(event)
                        }

                        Text {
                            id: clearAllLabel2
                            visible: Services.Clipboard.entries.length > 0
                            // irréversible : même garde-fou que ClipboardModule
                            // (confirmation 3s) plutôt qu'un effacement en un clic
                            property bool armed: false
                            property double armedAt: 0   // un double-clic ne vaut pas confirmation
                            text: armed ? "Confirmer ?" : "Effacer"
                            font.weight: (armed) ? Font.DemiBold : Font.Medium
                            color: Services.Theme.danger
                            font.pixelSize: 12
                            anchors.verticalCenter: parent.verticalCenter
                            Timer { id: clearDisarm2; interval: 3000; onTriggered: clearAllLabel2.armed = false }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (clearAllLabel2.armed) {
                                        if (Date.now() - clearAllLabel2.armedAt < 500) return;
                                        Services.Clipboard.clearAll();
                                        clearAllLabel2.armed = false;
                                        clearDisarm2.stop();
                                    } else {
                                        clearAllLabel2.armed = true;
                                        clearAllLabel2.armedAt = Date.now();
                                        clearDisarm2.restart();
                                    }
                                }
                            }
                        }
                    }

                    Rectangle { width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.06) }

                    Text {
                        visible: !Services.Clipboard.available
                        text: "cliphist absent ou en erreur — détails dans le menu Presse-papiers de la barre"
                        color: Services.Theme.textDim
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                        width: parent.width
                    }

                    Text {
                        visible: Services.Clipboard.available && root.filtered.length === 0
                        text: Services.Clipboard.entries.length === 0 ? "Historique vide" : "Aucun résultat"
                        color: Services.Theme.textDim
                        font.pixelSize: 13
                    }

                    // ListView (et non Flickable + Column + Repeater) : seules
                    // les lignes visibles sont instanciées. Avec ~750 entrées
                    // cliphist, le Repeater construisait les 750 lignes à
                    // chaque ouverture (mesuré 10/12 : 295 ms de gel). Gagne
                    // aussi le défilement auto quand on descend au clavier.
                    ListView {
                        id: scrollArea
                        width: parent.width
                        // hauteur exacte (lignes fixes de 40 px + 2 px d'écart) :
                        // contentHeight d'une ListView n'est qu'une estimation
                        height: Math.min(Math.max(0, count * 42 - 2), 360)
                        model: root.filtered
                        spacing: 2
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Connections {
                            target: root
                            function onSelectionMoved() {
                                if (root.selectedIndex >= 0 && root.selectedIndex < scrollArea.count)
                                    scrollArea.positionViewAtIndex(root.selectedIndex, ListView.Contain);
                            }
                            function onQueryChanged() { scrollArea.positionViewAtBeginning(); }
                        }

                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            required property int index

                            width: ListView.view.width
                            height: 40
                            radius: Services.Theme.radiusS
                            color: root.selectedIndex === row.index ? Services.Theme.accent : "transparent"
                            Behavior on color { ColorAnimation { duration: 90 } }

                            Row {
                                z: 1   // au-dessus de entryArea (déclarée après), sinon ✕ ne reçoit pas le clic
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                Components.ClipPreview {
                                    entry: row.modelData
                                    textColor: root.selectedIndex === row.index ? Services.Theme.bg : Services.Theme.text
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 26
                                }

                                Text {
                                    z: 1
                                    text: "✕"
                                    color: root.selectedIndex === row.index ? Services.Theme.bg : Services.Theme.danger
                                    font.pixelSize: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: entryArea.containsMouse || root.selectedIndex === row.index
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Services.Clipboard.deleteEntry(row.modelData.fullLine)
                                    }
                                }
                            }

                            MouseArea {
                                id: entryArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: mouse => root.hoverSelect(entryArea, mouse, row.index)
                                onClicked: {
                                    root.selectedIndex = row.index;
                                    root.activateSelected();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
