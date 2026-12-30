import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services as Services
import qs.components as Components
import qs.ui
// Aide-mémoire des commandes de base. Un clic sur une ligne copie la commande.
// Ouverture : Réglages rapides > Commandes Linux, ou
//   qs -p ~/.config/quickshell/bar ipc call commands toggle
Scope {
    id: root

    property bool visible: false
    property string targetScreen: ""
    property string query: ""
    property string copied: ""

    // c : commande (copiable) ; k : touche ; t : conseil ; d : explication
    // Les <mots> sont à remplacer par l'utilisateur.
    readonly property var sections: [
        { icon: "󰉋", title: "Fichiers et dossiers", rows: [
            { c: "ls", d: "voir les fichiers" },
            { c: "ls -a", d: "voir aussi les fichiers cachés" },
            { c: "cd <dossier>", d: "entrer dans un dossier" },
            { c: "cd ..", d: "revenir au dossier précédent" },
            { c: "cd", d: "retourner dans ton dossier perso" },
            { c: "pwd", d: "savoir où tu es" }
        ] },
        { icon: "󰏗", title: "Pacman · paquets officiels", rows: [
            { c: "sudo pacman -S <paquet>", d: "installer" },
            { c: "sudo pacman -Rns <paquet>", d: "supprimer, avec ses dépendances inutiles" },
            { c: "pacman -Ss <mot>", d: "chercher un paquet" },
            { c: "pacman -Qs <mot>", d: "chercher dans les paquets installés" },
            { c: "pacman -Q", d: "voir tout ce qui est installé" }
        ] },
        { icon: "󰖟", title: "Yay · officiels + AUR", note: "Jamais avec sudo", rows: [
            { c: "yay -S <paquet>", d: "installer" },
            { c: "yay -Rns <paquet>", d: "supprimer" },
            { c: "yay -Ss <mot>", d: "chercher" },
            { c: "yay -Syu", d: "tout mettre à jour" }
        ] },
        { icon: "󰊢", title: "Git · l'essentiel", rows: [
            { c: "git clone <url>", d: "télécharger un dépôt" },
            { c: "git pull", d: "récupérer les nouveautés" },
            { c: "git status", d: "voir ce que tu as modifié" },
            { c: "git add -A", d: "préparer toutes tes modifications" },
            { c: "git commit -m \"<message>\"", d: "les enregistrer" },
            { c: "git push", d: "les envoyer en ligne" }
        ] },
        { icon: "󰌌", title: "Astuces du terminal", rows: [
            { k: "Tab", d: "compléter le nom à ta place" },
            { k: "↑", d: "retrouver la commande précédente" },
            { k: "Ctrl + C", d: "arrêter la commande en cours" }
        ] },
        { icon: "󰀦", title: "À retenir", warn: true, rows: [
            { t: "sudo donne les droits admin : seulement pour installer ou supprimer avec pacman, ou si c'est demandé." },
            { t: "Lis la liste des paquets avant de confirmer une suppression." },
            { t: "Jamais « pacman -Sy paquet » : ça peut casser le système." }
        ] }
    ]
    readonly property var shown: {
        const norm = s => (s || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
        const q = norm(root.query.trim());
        if (!q) return root.sections;
        return root.sections.map(s => norm(s.title).includes(q) ? s
            : Object.assign({}, s, { rows: s.rows.filter(r => norm([r.c, r.k, r.d, r.t].join(" ")).includes(q)) }))
            .filter(s => s.rows.length > 0);
    }

    function open() {
        const m = Hyprland.focusedMonitor;
        root.targetScreen = m && m.name ? m.name : Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "";
        root.query = "";
        root.copied = "";
        Services.PopupManager.close();
        root.visible = true;
    }
    function close() { root.visible = false; root.query = ""; }
    function toggle() { if (root.visible) root.close(); else root.open(); }
    function copy(cmd) {
        // le mot à remplacer n'est pas copié : il reste à le taper
        Quickshell.execDetached(["wl-copy", "--", cmd.replace(/<[^>]*>/g, "")]);
        Services.Sounds.click();
        root.copied = cmd;
        copiedReset.restart();
    }
    Timer { id: copiedReset; interval: 1500; onTriggered: root.copied = "" }

    Connections {
        target: Services.PopupManager
        function onMenuRequested(name) {
            if (name === "commands") root.open();
            else if (root.visible) root.close();
        }
    }
    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root.visible && !Quickshell.screens.some(s => s.name === root.targetScreen)) root.close();
        }
    }
    IpcHandler {
        target: "commands"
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
            namespaceId: "lumishell-commands"
            cardWidth: 880
            cardMaxHeight: Math.max(300, height * 0.76)
            cardTopFraction: 0.12
            onDismissed: root.close()
            onShown: if (loadedItem) loadedItem.resetOnShow()

            content: Item {
                id: page
                function resetOnShow() { search.text = ""; flick.contentY = 0; search.focusField(); }
                implicitHeight: head.height + 12 + grid.height
                Keys.onEscapePressed: root.close()

                Item {
                    id: head
                    width: parent.width; height: 52
                    Components.PanelHeader {
                        width: parent.width - 300
                        anchors.verticalCenter: parent.verticalCenter
                        kicker: "Aide-mémoire"
                        title: "Commandes Linux"
                        sub: root.copied !== "" ? "󰄬  Copié : colle avec Ctrl + Maj + V" : "Clique sur une commande pour la copier"
                    }
                    Components.SearchField {
                        id: search
                        width: 280
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        placeholder: "Chercher : installer, git…"
                        onEdited: t => { root.query = t; flick.contentY = 0; }
                    }
                }

                Flickable {
                    id: flick
                    anchors.top: head.bottom; anchors.topMargin: 12
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    contentHeight: grid.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    // deux colonnes indépendantes (une seule sur un petit écran)
                    Row {
                        id: grid
                        readonly property int cols: flick.width >= 640 ? 2 : 1
                        width: flick.width
                        spacing: 12
                        Repeater {
                            model: grid.cols
                            delegate: Column {
                                id: column
                                required property int index
                                width: (grid.width - (grid.cols - 1) * grid.spacing) / grid.cols
                                spacing: 12
                                Repeater {
                                    model: root.shown.filter((s, i) => i % grid.cols === column.index)
                                    delegate: Components.GlassTile {
                                        id: tile
                                        required property var modelData
                                        readonly property color tone: modelData.warn ? Services.Theme.warning : Services.Theme.popupAccent
                                        width: column.width
                                        height: rows.implicitHeight + 24
                                        Column {
                                            id: rows
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                            anchors.margins: 12
                                            spacing: 2
                                            Item {
                                                width: parent.width; height: 26
                                                Text {
                                                    id: secIcon
                                                    x: 8
                                                    text: tile.modelData.icon; color: tile.tone; font.pixelSize: 16
                                                }
                                                Text {
                                                    anchors.left: secIcon.right; anchors.leftMargin: 8
                                                    anchors.verticalCenter: secIcon.verticalCenter
                                                    text: tile.modelData.title
                                                    color: Services.Theme.text; font.pixelSize: 14; font.weight: Font.Bold
                                                }
                                                Text {
                                                    visible: text !== ""
                                                    anchors.right: parent.right; anchors.rightMargin: 8
                                                    anchors.verticalCenter: secIcon.verticalCenter
                                                    text: tile.modelData.note ?? ""
                                                    color: Services.Theme.warning; font.pixelSize: 11; font.weight: Font.Bold
                                                }
                                            }
                                            Repeater {
                                                model: tile.modelData.rows
                                                delegate: Rectangle {
                                                    id: line
                                                    required property var modelData
                                                    readonly property bool isCmd: !!modelData.c
                                                    readonly property bool done: isCmd && root.copied === modelData.c
                                                    width: rows.width
                                                    height: lineCol.implicitHeight + 10
                                                    radius: Services.Theme.radiusS
                                                    color: isCmd && lineArea.containsMouse ? Services.Theme.surfaceHi : "transparent"
                                                    Column {
                                                        id: lineCol
                                                        anchors.left: parent.left; anchors.leftMargin: 8
                                                        anchors.right: lineIcon.left; anchors.rightMargin: 8
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        Text {
                                                            visible: text !== ""
                                                            width: parent.width; elide: Text.ElideRight
                                                            text: line.modelData.c ?? line.modelData.k ?? ""
                                                            color: tile.tone
                                                            font.family: line.isCmd ? "monospace" : Services.Theme.fontFamily
                                                            font.pixelSize: 13; font.weight: Font.Bold
                                                        }
                                                        Text {
                                                            width: parent.width; wrapMode: Text.WordWrap
                                                            text: line.modelData.d ?? line.modelData.t ?? ""
                                                            color: line.modelData.t ? Services.Theme.text : Services.Theme.textDim
                                                            font.pixelSize: 12
                                                        }
                                                    }
                                                    Text {
                                                        id: lineIcon
                                                        anchors.right: parent.right; anchors.rightMargin: 8
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: line.isCmd ? 16 : 0
                                                        text: line.done ? "󰄬" : "󰆏"
                                                        visible: line.isCmd && (line.done || lineArea.containsMouse)
                                                        color: line.done ? Services.Theme.success : Services.Theme.textDim
                                                        font.pixelSize: 14
                                                    }
                                                    MouseArea {
                                                        id: lineArea
                                                        anchors.fill: parent
                                                        enabled: line.isCmd
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.copy(line.modelData.c)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Text {
                    visible: root.shown.length === 0
                    anchors.top: head.bottom; anchors.topMargin: 4
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Aucune commande trouvée"
                    color: Services.Theme.textDim; font.pixelSize: 13
                }
            }
        }
    }
}
