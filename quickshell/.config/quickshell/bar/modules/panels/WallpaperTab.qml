import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services as Services
import qs.components as Components
import qs.ui
// Onglet fonds d'écran, en deux vues :
//   - Galerie   : la grille de miniatures, seule chose visible par défaut
//                 (clic = appliquer, ★ favori, ✕ retirer)
//   - Réglages  : écran cible, dossier, affichage, transition, vitesse,
//                 point de départ, rotation — une ligne = un réglage.

Item {
    id: root
    implicitWidth: 388
    implicitHeight: 440

    property string targetScreen: Services.Store.wallpaperTargetScreen
    property bool favoritesOnly: false
    property bool settingsView: false

    readonly property var displayedContents: favoritesOnly
        ? Services.WallpaperX.folderContents.filter(p => Services.WallpaperX.isFavorite(p))
        : Services.WallpaperX.folderContents

    function dimText() { return Services.Theme.textDim; }

    // bandeau de diagnostic en surimpression (la grille a une taille fixe)
    Components.HintBanner {
        z: 20
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 6
        visible: Services.SystemStats.lacks("awww") || Services.SystemStats.svcDown("awww-daemon")
        critical: true
        title: Services.SystemStats.lacks("awww") ? "awww est introuvable" : "Le démon de fonds d'écran ne tourne pas"
        text: Services.SystemStats.lacks("awww") ? "Impossible de changer le fond d'écran :" : "awww-daemon est arrêté, les changements de fond sont sans effet. Lance-le (ou ajoute-le à hyprland.lua) :"
        command: Services.SystemStats.lacks("awww") ? "sudo pacman -S awww" : "awww-daemon &"
    }

    // ---------- composants réutilisables ----------
    component Chip: Rectangle {
        id: chip
        property string label: ""
        property string icon: ""
        property bool sel: false
        property color swatch: "transparent"
        property color selColor: Services.Theme.popupAccent
        property bool enabledChip: true
        signal clicked()
        width: chipRow.implicitWidth + 24
        height: 34; radius: Services.Theme.radiusS
        opacity: enabledChip ? 1 : 0.4
        color: sel ? selColor : (chipMa.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07))
        Behavior on color { ColorAnimation { duration: 120 } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            Rectangle {
                visible: chip.swatch.a > 0
                anchors.verticalCenter: parent.verticalCenter
                width: 16; height: 16; radius: 8
                color: chip.swatch
                border.width: chip.sel ? 2 : 1
                border.color: chip.sel ? Services.Theme.bg : Services.Theme.hairline
                Text {
                    anchors.centerIn: parent
                    visible: chip.sel
                    text: "✓"; font.pixelSize: 11; font.bold: true
                    color: Services.Theme.bg
                }
            }
            Text { visible: chip.icon !== ""; text: chip.icon; font.pixelSize: 14; font.weight: Font.Bold; color: chip.sel ? Services.Theme.bg : Services.Theme.text; anchors.verticalCenter: parent.verticalCenter }
            Text { visible: chip.label !== ""; text: chip.label; font.pixelSize: 13; font.weight: (chip.sel) ? Font.Bold : Font.Medium; color: chip.sel ? Services.Theme.bg : Services.Theme.text; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { id: chipMa; anchors.fill: parent; hoverEnabled: enabledChip; enabled: chip.enabledChip; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
    }

    component SettingRow: Column {
        property string title: ""
        default property alias content: holder.data
        width: parent ? parent.width : 300
        spacing: 8
        Text { text: parent.title; color: Services.Theme.textDim; font.pixelSize: 13; font.weight: Font.Bold; font.letterSpacing: 0.8 }
        Flow { id: holder; width: parent.width; spacing: 6 }
    }

    // ---------- barre du haut ----------
    Row {
        id: topBar
        width: parent.width
        height: 40
        spacing: 6

        // segmenté Galerie / Réglages
        Repeater {
            model: [{ l: "Galerie", i: "󰋩" }, { l: "Réglages", i: "󰒓" }]
            delegate: Chip {
                height: 40; radius: Services.Theme.radiusS
                label: modelData.l; icon: modelData.i
                sel: root.settingsView === (index === 1)
                onClicked: root.settingsView = (index === 1)
            }
        }

    }

    // actions de la galerie, alignées à droite
    Row {
        visible: !root.settingsView
        spacing: 6
        anchors.right: parent.right
        anchors.verticalCenter: topBar.verticalCenter
        Chip { icon: "★"; sel: root.favoritesOnly; selColor: Services.Theme.warning; onClicked: root.favoritesOnly = !root.favoritesOnly }
        Chip { icon: "󰒟"; onClicked: Services.WallpaperX.shuffleNow(root.targetScreen) }
        Chip { icon: "+"; label: "Image"; sel: true; onClicked: Services.WallpaperX.pickImage(root.targetScreen) }
    }

    // ---------- vue Galerie ----------
    Item {
        id: galleryView
        anchors.top: topBar.bottom; anchors.topMargin: 10
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        visible: !root.settingsView

        Text {
            id: countLine
            text: root.displayedContents.length + (root.displayedContents.length > 1 ? " fonds d'écran" : " fond d'écran")
                  + (root.favoritesOnly ? "  ·  favoris" : "")
            color: Services.Theme.textDim
            font.pixelSize: 13
        }

        // état vide
        Column {
            visible: root.displayedContents.length === 0
            anchors.centerIn: parent
            spacing: 10
            Text { text: "󰋩"; font.pixelSize: 40; color: Services.Theme.textDim; anchors.horizontalCenter: parent.horizontalCenter }
            Text {
                text: root.favoritesOnly ? "Aucun favori pour le moment" : "Aucune image dans ce dossier"
                color: Services.Theme.textDim; font.pixelSize: 14
                anchors.horizontalCenter: parent.horizontalCenter
            }
            Chip { visible: !root.favoritesOnly; anchors.horizontalCenter: parent.horizontalCenter; icon: "󰑐"; label: "Rescanner"; onClicked: Services.WallpaperX.listFolder() }
        }

        GridView {
            id: grid
            anchors.top: countLine.bottom; anchors.topMargin: 8
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            cellWidth: Math.floor(width / 3)
            cellHeight: Math.round(cellWidth * 0.66)
            visible: root.displayedContents.length > 0
            model: root.displayedContents
            cacheBuffer: cellHeight * 2   // pré-charge 2 rangées hors écran : défilement sans trous
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        delegate: Rectangle {
            id: wallCard
            readonly property bool isCurrent: {
                const target = root.targetScreen || (Quickshell.screens[0]?.name ?? "");
                return Services.WallpaperX.currentPerScreen[target] === modelData;
            }
            readonly property bool isFav: Services.WallpaperX.isFavorite(modelData)
            readonly property bool isApplying: Services.WallpaperX.applyingPath === modelData
            // coche centrale affichée un court instant, puis badge de coin
            property bool justApplied: false
            onIsApplyingChanged: {
                justApplied = !isApplying && Services.WallpaperX.lastAppliedPath === modelData;
                if (justApplied) appliedTimer.restart();
            }
            Timer { id: appliedTimer; interval: 900; onTriggered: wallCard.justApplied = false }
            // HoverHandler : reste vrai au-dessus des boutons ★ et ✕, alors que
            // wallMouse perd le survol (les boutons clignotaient)
            HoverHandler { id: cardHover }

            width: grid.cellWidth - 8; height: grid.cellHeight - 8
            radius: Services.Theme.radiusS
            color: Qt.rgba(0, 0, 0, 0.25)
            border.width: isCurrent ? 2 : 0
            border.color: Services.Theme.popupAccent

            opacity: entranceTimer.running ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            // cascade seulement à l'ouverture : un délégué créé en cours de défilement apparaît tout de suite
            Timer { id: entranceTimer; interval: grid.contentY > 0 ? 1 : Math.min(index, 12) * 25; running: true }

            Image {
                id: thumbImg
                anchors.fill: parent
                anchors.margins: 3
                // miniature en cache (~30 Ko) dès qu'elle existe, l'original sinon
                source: "file://" + Services.WallpaperX.thumbFor(modelData).split("/").map(encodeURIComponent).join("/")
                fillMode: Image.PreserveAspectCrop
                // taille de décodage FIXE (cellule × densité d'écran) : ne
                // re-décode plus l'image à chaque variation de largeur
                // pendant l'animation du menu, ni en 2× inutilement
                sourceSize: Qt.size(Math.ceil(grid.cellWidth * Screen.devicePixelRatio),
                                    Math.ceil(grid.cellHeight * Screen.devicePixelRatio))
                asynchronous: true
                // fondu à l'arrivée au lieu d'un "pop" quand le décodage finit
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 180 } }

            }

            // voile qui s'assombrit pendant l'application, pour détacher
            // visuellement l'image du reste et faire ressortir le check
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "black"
                opacity: wallCard.isApplying ? 0.35 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }

            // coche centrale pendant l'application
            Rectangle {
                anchors.centerIn: parent
                width: 34; height: 34; radius: Services.Theme.radiusS
                color: Services.Theme.popupAccent
                opacity: wallCard.isApplying || wallCard.justApplied ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
                Text { anchors.centerIn: parent; text: "✓"; font.pixelSize: 16; font.weight: Font.Bold; color: Services.Theme.bg }
            }

            Rectangle {
                visible: isCurrent && !wallCard.isApplying && !wallCard.justApplied
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 6
                width: 18; height: 18; radius: Services.Theme.radiusS
                color: Services.Theme.popupAccent
                Text { anchors.centerIn: parent; text: "✓"; font.pixelSize: 11; color: Services.Theme.bg; font.weight: Font.Bold }
            }

            // z:1 nécessaire : wallMouse (plus bas) est déclaré après ces
            // boutons et couvre toute la carte — sans z il passerait
            // au-dessus et le clic sur ★/✕ appliquerait le fond d'écran
            // au lieu de faire son action propre.
            Rectangle {
                z: 1
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 6
                width: 18; height: 18; radius: Services.Theme.radiusS
                color: Qt.rgba(0,0,0,0.5)
                visible: cardHover.hovered || wallCard.isFav
                Text {
                    anchors.centerIn: parent
                    text: wallCard.isFav ? "★" : "☆"
                    font.pixelSize: 12
                    color: wallCard.isFav ? Services.Theme.warning : "white"
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -3
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Services.WallpaperX.toggleFavorite(modelData)
                }
            }

            // retirer de la liste : au survol seulement, pour ne pas
            // encombrer visuellement les miniatures en permanence
            Rectangle {
                z: 1
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.margins: 6
                width: 18; height: 18; radius: Services.Theme.radiusS
                color: removeArea.containsMouse ? Services.Theme.danger : Qt.rgba(0,0,0,0.5)
                visible: cardHover.hovered
                Behavior on color { ColorAnimation { duration: 120 } }
                Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 11; color: "white" }
                MouseArea {
                    id: removeArea
                    anchors.fill: parent
                    anchors.margins: -3
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Services.WallpaperX.hideFromList(modelData)
                    ToolTip.visible: containsMouse
                    ToolTip.text: "Retirer de la liste"
                    ToolTip.delay: 500
                }
            }

            MouseArea {
                id: wallMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Services.WallpaperX.setWallpaper(modelData, root.targetScreen)
            }
        }
        }
    }

    // ---------- vue Réglages ----------
    Flickable {
        id: settingsFlick
        anchors.top: topBar.bottom; anchors.topMargin: 10
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        visible: root.settingsView
        contentWidth: width
        contentHeight: setCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: setCol
            width: settingsFlick.width - 6
            spacing: 18

            SettingRow {
                title: "ÉCRAN CIBLE"
                Chip { label: "Tous"; sel: root.targetScreen === ""; onClicked: Services.Store.wallpaperTargetScreen = "" }
                Repeater {
                    model: Quickshell.screens
                    delegate: Chip { label: modelData.name; sel: root.targetScreen === modelData.name; onClicked: Services.Store.wallpaperTargetScreen = modelData.name }
                }
            }

            SettingRow {
                title: "DOSSIER"
                Text {
                    width: parent.width
                    text: Services.Store.wallpaperFolder || (Quickshell.env("HOME") + "/Pictures/Wallpaper")
                    color: Services.Theme.text; font.pixelSize: 13
                    elide: Text.ElideMiddle
                }
                Chip { icon: "󰉋"; label: "Changer"; onClicked: Services.WallpaperX.pickFolder() }
                Chip { icon: "󰏌"; label: "Ouvrir"; onClicked: Services.WallpaperX.openFolder() }
            }

            SettingRow {
                title: "AFFICHAGE"
                Repeater {
                    model: [{k:"crop", l:"Remplir"}, {k:"fit", l:"Ajuster"}, {k:"no", l:"Centrer"}]
                    delegate: Chip { label: modelData.l; sel: Services.Store.wallpaperFillMode === modelData.k; onClicked: Services.Store.wallpaperFillMode = modelData.k }
                }
            }

            SettingRow {
                title: "TRANSITION"
                Chip {
                    icon: "󰒟"; label: "Aléatoire"
                    sel: Services.WallpaperX.randomTransition; selColor: Services.Theme.accent3
                    onClicked: Services.WallpaperX.toggleRandomTransition()
                }
                Repeater {
                    model: Services.WallpaperX.transitionOptions
                    delegate: Chip {
                        label: modelData.l
                        sel: Services.Store.wallpaperTransition === modelData.k && !Services.WallpaperX.randomTransition
                        selColor: Services.Theme.accent3
                        enabledChip: !Services.WallpaperX.randomTransition
                        onClicked: Services.Store.wallpaperTransition = modelData.k
                    }
                }
            }

            SettingRow {
                title: "THÈME"
                Chip {
                    icon: "󰸌"; label: "Adapté au fond d'écran"
                    sel: Services.Store.dynamicThemeEnabled; selColor: Services.Theme.popupAccent
                    onClicked: Services.Theme.setDynamicEnabled(true)
                }
                Chip {
                    label: "Thème fixe"
                    sel: !Services.Store.dynamicThemeEnabled
                    onClicked: Services.Theme.setDynamicEnabled(false)
                }
            }

            SettingRow {
                visible: Services.Store.dynamicThemeEnabled
                title: "COULEUR D’ACCENT"
                Repeater {
                    model: Services.Theme.accentChoices
                    delegate: Chip {
                        required property int index
                        required property string modelData
                        label: ["Auto", "Accent 2", "Accent 3"][index]
                        swatch: modelData
                        selColor: swatch
                        sel: Services.Theme.accentIndex === index
                        enabledChip: !!Services.WallpaperX.lastAppliedPath && !Services.DynamicTheme.extracting
                        onClicked: Services.Theme.selectAccent(index)
                    }
                }
                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    font.pixelSize: 13
                    color: Services.Theme.textDim
                    text: Services.DynamicTheme.extracting ? "Analyse du fond d’écran…"
                        : Services.DynamicTheme.lastExtractFailed ? "Extraction impossible. Palette précédente conservée."
                        : !Services.WallpaperX.lastAppliedPath || !Services.Theme.accentChoices.length
                            ? "Choisissez un fond d’écran pour obtenir sa palette." : ""
                    visible: text.length > 0
                }
            }

            SettingRow {
                title: "VITESSE"
                Repeater {
                    model: [{v: 0.6, l: "Rapide"}, {v: 1.2, l: "Normale"}, {v: 2.2, l: "Lente"}]
                    delegate: Chip { label: modelData.l; sel: Math.abs(Services.WallpaperX.transitionDuration - modelData.v) < 0.05; onClicked: Services.WallpaperX.setTransitionDuration(modelData.v) }
                }
            }

            SettingRow {
                title: "POINT DE DÉPART"
                Repeater {
                    model: Services.WallpaperX.positionOptions
                    delegate: Chip { label: modelData.l; sel: Services.WallpaperX.transitionPosition === modelData.k; onClicked: Services.WallpaperX.setTransitionPosition(modelData.k) }
                }
            }

            SettingRow {
                title: "ROTATION"
                Repeater {
                    model: [{k:"static", l:"Statique"}, {k:"slideshow", l:"Diaporama"}]
                    delegate: Chip { label: modelData.l; sel: Services.Store.wallpaperMode === modelData.k; selColor: Services.Theme.accent3; onClicked: Services.Store.wallpaperMode = modelData.k }
                }
                Row {
                    visible: Services.Store.wallpaperMode === "slideshow"
                    spacing: 8
                    height: 34
                    Text { text: "toutes les"; color: Services.Theme.textDim; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle {
                        width: 48; height: 34; radius: Services.Theme.radiusS
                        color: Qt.rgba(1, 1, 1, 0.1)
                        anchors.verticalCenter: parent.verticalCenter
                        TextInput {
                            font.family: Services.Theme.fontFamily
                            anchors.fill: parent
                            horizontalAlignment: TextInput.AlignHCenter
                            verticalAlignment: TextInput.AlignVCenter
                            text: Math.round(Services.Store.slideshowIntervalSec / 60)
                            color: Services.Theme.text
                            font.pixelSize: 14; font.weight: Font.Bold
                            validator: IntValidator { bottom: 1; top: 1440 }
                            onEditingFinished: Services.Store.slideshowIntervalSec = parseInt(text) * 60
                        }
                    }
                    Text { text: "min"; color: Services.Theme.textDim; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }
    }
}
