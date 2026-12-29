import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.services as Services
import qs.components as Components
import qs.ui
// Launcher natif Quickshell (apps + calculatrice) — remplace rofi.
// Overlay plein écran, focus clavier exclusif tant qu'ouvert, se ferme
// sur Échap ou clic extérieur.
//
// Ouverture : qs ipc call launcher toggle   (bind Super+R / Super+D)
// Fermeture : qs ipc call launcher close    (Échap, clic dehors, lancement)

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
    // Émis quand la sélection bouge au CLAVIER : la liste s'y fait défiler
    // (pas au survol souris, sinon elle sauterait sous le curseur).
    signal selectionMoved()

    readonly property var results: Services.AppLauncher.search(root.query)
    readonly property var calcValue: Services.AppLauncher.calcResult(root.query)
    readonly property bool hasCalc: root.calcValue !== null

    // Le survol ne doit changer la sélection que si la souris BOUGE
    // réellement : sans ça, la liste qui apparaît (ou se filtre) sous un
    // curseur immobile déclenche un "entered" et vole la sélection du
    // premier résultat. On mémorise la dernière position (coordonnées
    // scène) ; le tout premier évènement après ouverture et tout évènement
    // à position identique sont ignorés.
    property real lastMouseX: -1
    property real lastMouseY: -1
    function hoverSelect(area, mouse, flatIdx) {
        const p = area.mapToItem(null, mouse.x, mouse.y);
        const first = root.lastMouseX < 0;
        const moved = p.x !== root.lastMouseX || p.y !== root.lastMouseY;
        root.lastMouseX = p.x;
        root.lastMouseY = p.y;
        if (!first && moved) root.selectedIndex = flatIdx;
    }

    function open() {
        root.query = "";
        root.selectedIndex = 0;
        root.lastMouseX = -1;
        root.lastMouseY = -1;
        root.pickScreen();
        // un seul menu à la fois : ferme celui de la barre et le presse-papiers
        Services.PopupManager.close();
        Services.PopupManager.menuRequested("launcher");
        root.visible = true;
    }
    // On vide la recherche À LA FERMETURE (fenêtre déjà masquée) et pas
    // seulement à l'ouverture : sinon l'ancien texte reste affiché le temps
    // que le reset arrive, et la liste complète est reconstruite pendant
    // l'animation d'ouverture (d'où l'ouverture qui "traîne").
    function close() {
        root.visible = false;
        root.query = "";
        root.selectedIndex = 0;
    }
    function toggle() {
        if (root.visible) root.close(); else root.open();
    }

    function totalCount() {
        return (root.hasCalc ? 1 : 0) + root.results.length;
    }

    function moveSelection(delta) {
        const n = root.totalCount();
        if (n === 0) return;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
        root.selectionMoved();
    }

    function activateSelected() {
        if (root.hasCalc && root.selectedIndex === 0) {
            Services.AppLauncher.copyToClipboard(String(root.calcValue));
            root.close();
            return;
        }
        const idx = root.selectedIndex - (root.hasCalc ? 1 : 0);
        const entry = root.results[idx];
        if (entry) {
            Services.AppLauncher.launch(entry);
            root.close();
        }
    }

    Connections {
        target: Services.PopupManager
        function onMenuRequested(name) { if (name === "clipboard" && root.visible) root.close(); }
    }
    // écran débranché pendant l'ouverture : la fenêtre a disparu avec lui
    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root.visible && !Quickshell.screens.some(s => s.name === root.targetScreen)) root.close();
        }
    }

    IpcHandler {
        target: "launcher"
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
            namespaceId: "lumishell-launcher"
            cardWidth: 600
            cardMaxHeight: 460
            onDismissed: root.close()
            onShown: if (loadedItem) loadedItem.resetOnShow()

            content: Item {
                property alias focusTarget: input
                function resetOnShow() { input.text = root.query; } // repart vide (reset par root.open())
                // Lié directement à la hauteur réelle de col (searchRow +
                // divider + Flickable, espacements compris) : l'ancienne
                // formule à la main ("searchRow.height + 11 + ...") oubliait
                // un des deux espacements de 10px de col, donc sous-estimait
                // systématiquement la hauteur réellement nécessaire — ce qui
                // désynchronisait cardMaxHeight (OverlayFrame) et ce que la
                // card accordait réellement au contenu, d'où le débordement
                // sous le launcher visible une fois les lignes agrandies.
                implicitHeight: col.height
                clip: true // garde-fou : rien ne doit jamais déborder visuellement de la card

                // Le champ suit root.query dans les deux sens : un reset
                // (fermeture / ouverture) le vide immédiatement, sans
                // attendre le signal "shown" d'OverlayFrame.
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
                            text: "󰍉"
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
                            width: parent.width - 34
                            height: parent.height
                            verticalAlignment: TextInput.AlignVCenter
                            color: Services.Theme.text
                            font.pixelSize: 17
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
                                text: "Rechercher une application, calculer…"
                                color: Services.Theme.textDim
                                font.pixelSize: 17
                                font.family: Services.Theme.fontFamily
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Keys.onPressed: event => overlayKeys.handle(event)
                        }
                    }

                    Rectangle { width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.06) }

                    // ListView (et non Flickable + Column + Repeater) : seules
                    // les lignes visibles sont instanciées. Avant, les ~150
                    // applications étaient toutes construites (icône,
                    // textes, zone souris...) à chaque ouverture, d'où la
                    // lenteur. Gagne au passage le défilement automatique
                    // quand on descend au clavier.
                    ListView {
                        id: scrollArea
                        width: parent.width
                        // Plafond dérivé de frame.cardMaxHeight (cf. historique :
                        // un plafond en dur désynchronisait la card et la liste).
                        readonly property real maxHeight: frame.cardMaxHeight - 32 - searchRow.height - col.spacing * 2 - 1
                        height: Math.min(contentHeight, scrollArea.maxHeight)
                        model: root.results
                        spacing: 2
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        function ensureVisible() {
                            const i = root.selectedIndex - (root.hasCalc ? 1 : 0);
                            if (i < 0) scrollArea.positionViewAtBeginning();
                            else scrollArea.positionViewAtIndex(i, ListView.Contain);
                        }
                        Connections {
                            target: root
                            function onSelectionMoved() { scrollArea.ensureVisible(); }
                            function onQueryChanged() { scrollArea.positionViewAtBeginning(); }
                        }

                        // Ligne calculatrice : en-tête de la liste (hauteur 0 s'il n'y a pas de calcul)
                        header: Item {
                            width: scrollArea.width
                            height: root.hasCalc ? 50 : 0
                            visible: root.hasCalc

                            Rectangle {
                                id: calcRow
                                width: parent.width
                                height: 48
                                radius: Services.Theme.radiusS
                                color: root.selectedIndex === 0 ? Services.Theme.accent : "transparent"
                                Behavior on color { ColorAnimation { duration: 90 } }

                                Row {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10
                                    Text { text: "󰪚"; font.pixelSize: 16; color: root.selectedIndex === 0 ? Services.Theme.bg : Services.Theme.accent3; anchors.verticalCenter: parent.verticalCenter
                                        Behavior on color { ColorAnimation { duration: 90 } }
                                    }
                                    Text {
                                        text: root.query + " = " + (root.calcValue ?? "")
                                        color: root.selectedIndex === 0 ? Services.Theme.bg : Services.Theme.text
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                        anchors.verticalCenter: parent.verticalCenter
                                        Behavior on color { ColorAnimation { duration: 90 } }
                                    }
                                }
                                MouseArea {
                                    id: calcArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPositionChanged: mouse => root.hoverSelect(calcArea, mouse, 0)
                                    onClicked: root.activateSelected()
                                }
                            }
                        }

                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property int flatIndex: index + (root.hasCalc ? 1 : 0)
                            readonly property bool selected: root.selectedIndex === row.flatIndex

                            width: ListView.view.width
                            height: 48
                            radius: Services.Theme.radiusS
                            color: row.selected ? Services.Theme.accent : "transparent"
                            Behavior on color { ColorAnimation { duration: 90 } }

                            Row {
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 12

                                // Fond uni derrière l'icône : certaines icônes (ex. Firefox
                                // navigation privée) sont transparentes ou très proches du
                                // fond du launcher — sans ce socle, deux entrées d'une même
                                // app (normale / privée) deviennent impossibles à distinguer
                                // au premier coup d'œil.
                                Rectangle {
                                    width: 32
                                    height: 32
                                    radius: Services.Theme.radiusS
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: row.selected ? Qt.rgba(Services.Theme.bg.r, Services.Theme.bg.g, Services.Theme.bg.b, 0.14) : Services.Theme.surfaceHi

                                    IconImage {
                                        id: appIcon
                                        anchors.centerIn: parent
                                        source: Quickshell.iconPath(row.modelData.icon, true) // "" si absente du thème : pas de warning, la lettre de repli s'affiche
                                        implicitSize: 22
                                        visible: status === Image.Ready
                                    }

                                    // Repli lisible si l'icône ne se résout pas (évite une
                                    // case vide/identique entre plusieurs entrées).
                                    Text {
                                        anchors.centerIn: parent
                                        visible: appIcon.status !== Image.Ready
                                        text: (row.modelData.name ?? "?").trim().charAt(0).toUpperCase()
                                        color: row.selected ? Services.Theme.bg : Services.Theme.accent3
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                    }
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 44
                                    spacing: 1

                                    // Pas de cache sur la nuance : "Firefox" et "Firefox —
                                    // navigation privée" ne se distinguent souvent QUE par
                                    // la fin du nom, donc jamais tronquer au point de les
                                    // rendre identiques à l'œil.
                                    Text {
                                        text: row.modelData.name
                                        color: row.selected ? Services.Theme.bg : Services.Theme.text
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                        font.family: Services.Theme.fontFamily
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                    Text {
                                        visible: text.length > 0
                                        text: row.modelData.genericName ?? ""
                                        color: row.selected ? Qt.rgba(Services.Theme.bg.r, Services.Theme.bg.g, Services.Theme.bg.b, 0.75) : Services.Theme.textDim
                                        font.pixelSize: 12
                                        font.family: Services.Theme.fontFamily
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                }
                            }

                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: mouse => root.hoverSelect(rowArea, mouse, row.flatIndex)
                                onClicked: {
                                    // clic = sélection explicite de cette ligne
                                    root.selectedIndex = row.flatIndex;
                                    root.activateSelected();
                                }
                            }
                        }
                    }

                    Text {
                        visible: root.results.length === 0 && !root.hasCalc && root.query.length > 0
                        text: "Aucun résultat"
                        color: Services.Theme.textDim
                        font.pixelSize: 13
                        anchors.horizontalCenter: parent.horizontalCenter
                        topPadding: 10
                        bottomPadding: 10
                    }
                }
            }
        }
    }
}
