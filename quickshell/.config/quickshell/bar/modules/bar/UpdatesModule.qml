import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.components as Components
import qs.services as Services
import qs.ui
Components.Pill {
    id: root
    hue: Services.Theme.aqua
    // toujours visible : une coche quand le système est à jour
    implicitWidth: row.implicitWidth + 24
    clip: true
    active: Services.PopupManager.isOpenFor(root)
    onClicked: Services.PopupManager.toggleFor(root, updatesPanelComponent, Services.Theme.menuM)
    onMiddleClicked: updx.refresh()

    readonly property var updx: Services.UpdatesX
    // clic sur la notification "nouvelles mises à jour" -> ouvre ce menu
    Connections {
        target: Services.UpdatesX
        function onOpenRequested() {
            Services.PkgManager.tab = "updates";   // pas le dernier onglet utilisé
            if (!Services.PopupManager.isOpenFor(root)) Services.PopupManager.openFor(root, updatesPanelComponent, Services.Theme.menuM);
        }
    }
    // état "occupé" affiché dans la tuile : installation > téléchargement
    readonly property real busyProgress: updx.updateRunning ? updx.installProgress : updx.prefetching ? updx.prefetchProgress : -1
    tip: ({
        title: updx.checking ? "Recherche des mises à jour…"
             : updx.count === 0 ? "Système à jour" : updx.count + " mise" + (updx.count > 1 ? "s" : "") + " à jour disponible" + (updx.count > 1 ? "s" : ""),
        rows: [["Dépôts", updx.repoError ? "erreur" : String(updx.repoCount)]]
            .concat(updx.helper ? [["AUR (" + updx.helper + ")", updx.aurError ? "erreur" : String(updx.aurCount)]] : [])
            .concat(updx.hasFlatpak ? [["Flatpak", updx.flatpakError ? "erreur" : String(updx.flatpakCount)]] : [])
            .concat(updx.dlTotalBytes > 0 ? [["Taille", updx.fmtBytes(updx.dlTotalBytes)]] : [])
            .concat(updx.prefetching ? [["Téléchargement", Math.round(updx.prefetchProgress * 100) + " %  · " + updx.fmtBytes(updx.prefetchSpeed) + "/s"]]
                  : updx.readyToInstall ? [["Téléchargement", "terminé, prêt à installer"]] : [])
            .concat(updx.updateRunning ? [["Installation", updx.installTotal > 0 ? updx.installDone + " / " + updx.installTotal : "en cours…"]] : [])
            .concat(updx.rebootNeeded ? [["Redémarrage", "nécessaire"]] : [])
            .concat(updx.pacnewCount > 0 ? [[".pacnew", String(updx.pacnewCount)]] : [])
            .concat(updx.hasRecentNews ? [["Actu Arch", "nouvelle annonce à lire"]] : [])
            .concat([["Vérifié", updx.lastChecked ? Qt.formatTime(updx.lastChecked, "hh:mm") : "—"]])
    })

    readonly property color statusColor: Services.UpdatesX.rebootNeeded ? Services.Theme.danger
                                        : Services.UpdatesX.hasError && Services.UpdatesX.count === 0 ? Services.Theme.warning
                                        : Services.UpdatesX.count === 0 ? root.iconColor
                                        : root.iconColor

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Services.UpdatesX.updateRunning ? "󰏔"
                  : Services.UpdatesX.prefetching ? "󰇚"
                  : Services.UpdatesX.rebootNeeded && Services.UpdatesX.count === 0 ? "󰜉"
                  : Services.UpdatesX.hasError && Services.UpdatesX.count === 0 ? "󰀦"
                  : Services.UpdatesX.count === 0 ? "󰄬" : "󰚰"; font.pixelSize: 14; color: root.statusColor
            Behavior on color { ColorAnimation { duration: 180 } }
            // paquets déjà téléchargés : point vert sur l'icône
            Rectangle {
                visible: Services.UpdatesX.readyToInstall && !Services.UpdatesX.updateRunning
                anchors.right: parent.right; anchors.rightMargin: -3
                anchors.top: parent.top
                width: 6; height: 6; radius: 3
                color: Services.Theme.success
            }
        }
        Components.BarBadge {
            anchors.verticalCenter: parent.verticalCenter
            visible: Services.UpdatesX.count > 0 || root.busyProgress >= 0
            text: Services.UpdatesX.updateRunning
                  ? (Services.UpdatesX.installTotal > 0 ? Services.UpdatesX.installDone + "/" + Services.UpdatesX.installTotal : "…")
                  : Services.UpdatesX.prefetching ? Math.round(Services.UpdatesX.prefetchProgress * 100) + "%"
                  : Services.UpdatesX.count
        }
        // annonce Arch récente à lire avant de mettre à jour
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: Services.UpdatesX.hasRecentNews
            text: "󰎕"; font.pixelSize: 14
            color: Services.Theme.warning
        }
    }

    // fine jauge sous le contenu pendant un téléchargement / une installation
    // (mise à jour par paliers, sans animation continue)
    Rectangle {
        visible: root.busyProgress >= 0
        anchors.bottom: parent.bottom; anchors.bottomMargin: 3
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 16; height: 2; radius: 3
        color: Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, 0.12)
        Rectangle {
            height: parent.height; radius: 3
            width: parent.width * Math.max(0.04, root.busyProgress)
            color: root.hue
        }
    }
    Component {
        id: updatesPanelComponent
        Column {
            id: panel
            width: 372
            spacing: 10

            readonly property var upd: Services.UpdatesX
            readonly property var ps: Services.PkgSearch
            readonly property var pm: Services.PkgManager
            readonly property string tab: pm.tab

            readonly property color stateColor: upd.rebootNeeded ? Services.Theme.danger
                                              : upd.hasError && upd.count === 0 ? Services.Theme.warning
                                              : upd.count === 0 ? Services.Theme.success
                                              : upd.hasRecentNews ? Services.Theme.warning : root.hue

            function srcColor(s) { return s === "aur" ? Services.Theme.accent3 : s === "flatpak" ? Services.Theme.warning : root.hue }
            function srcLabel(s) { return s === "aur" ? "AUR" : s === "flatpak" ? "Flatpak" : "Dépôts" }
            function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
            function ago(d) {
                if (!d) return "jamais";
                const m = Math.floor((Date.now() - d.getTime()) / 60000);
                if (m < 1) return "à l'instant";
                if (m < 60) return "il y a " + m + " min";
                if (m < 1440) return "il y a " + Math.floor(m / 60) + " h";
                return "il y a " + Math.floor(m / 1440) + " j";
            }
            function shortDate(d) { return d ? ("0" + d.getDate()).slice(-2) + "/" + ("0" + (d.getMonth() + 1)).slice(-2) : "" }
            // version venue d'un dépôt, affichée en StyledText : une balise <img> y chargerait une URL
            function esc(s) { return (s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
            function plural(n, one, many) { return n + " " + (n > 1 ? many : one) }

            Component.onCompleted: { upd.refreshIfStale(); Services.ShellUpdate.refreshIfStale(); if (tab === "installed") pm.ensureLoaded(); }
            onTabChanged: if (tab === "installed") pm.ensureLoaded()

            // ================= Diagnostics (seulement en cas de souci) =================
            Components.HintBanner {
                visible: !panel.upd.hasCheckupdates
                title: "pacman-contrib manquant"
                text: "checkupdates est absent : la vérification utilise un mode dégradé qui peut montrer des données périmées :"
                command: "sudo pacman -S pacman-contrib"
            }

            // ================= En-tête : état du système en un coup d'œil =================
            Components.PanelHeader {
                accentColor: panel.stateColor
                kicker: "Paquets"
                title: panel.upd.updateRunning ? (panel.upd.opTitle || "Opération en cours")
                            : panel.upd.rebootNeeded ? "Redémarrage requis"
                            : panel.upd.checking && panel.upd.count === 0 ? "Vérification…"
                            : panel.upd.count === 0 ? (panel.upd.hasError ? "Vérification incomplète" : "Système à jour")
                            : panel.plural(panel.upd.count, "mise à jour", "mises à jour")
                sub: (panel.upd.checking ? "Vérification en cours" : "Vérifié " + panel.ago(panel.upd.lastChecked))
                            + (panel.upd.dlTotalBytes > 0 && panel.upd.count > 0 ? "  ·  " + panel.upd.fmtBytes(panel.upd.dlTotalBytes) : "")
                            + "  ·  " + panel.upd.helperLabel + (panel.upd.hasFlatpak ? " + flatpak" : "")
                Components.RoundButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰑐"; name: "Vérifier maintenant"
                    tone: root.hue
                    spinning: panel.upd.checking
                    onActivated: panel.tab === "installed" ? panel.pm.reload() : (panel.upd.refresh(), Services.ShellUpdate.refresh())
                }
            }

            // ================= Onglets =================
            Components.ChipRow {
                width: parent.width
                current: panel.tab
                model: [
                    { id: "updates", icon: "󰚰", label: "Mises à jour" + (panel.upd.count > 0 ? "  " + panel.upd.count : "") },
                    { id: "search", icon: "󰍉", label: "Chercher" },
                    { id: "installed", icon: "󰏗", label: "Installés" }
                ]
                onPicked: id => panel.pm.tab = id
            }

            // ================= Action principale (tous onglets pendant une opération) =================
            Rectangle {
                id: mainBtn
                visible: panel.upd.updateRunning || (panel.tab === "updates" && panel.upd.count > 0)
                width: parent.width; height: 46; radius: Services.Theme.radius
                readonly property bool running: panel.upd.updateRunning
                readonly property string runLabel: {
                    const u = panel.upd;
                    if (u.installPhase === "failed") return "Erreur — voir le terminal";
                    if (u.installPhase === "hooks") return "Finalisation…";
                    if (u.opMode !== "upgrade" && u.opMode !== "") return "En cours dans le terminal…";
                    if (u.installDone > 0 || u.installPhase === "install")
                        return "Installation " + u.installDone + (u.installTotal > 0 ? " / " + u.installTotal : "");
                    return "Préparation…";
                }
                color: running ? panel.tint(panel.stateColor, 0.22)
                     : allArea.containsMouse ? Qt.lighter(panel.stateColor, 1.12) : panel.stateColor
                Behavior on color { ColorAnimation { duration: 140 } }
                clip: true
                Rectangle {
                    visible: mainBtn.running
                    width: parent.width * panel.upd.installProgress
                    height: parent.height
                    color: panel.tint(panel.stateColor, 0.55)
                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    Text { text: mainBtn.running ? "󰏔" : panel.upd.readyToInstall ? "󰄬" : "󰚰"; font.pixelSize: 16; color: mainBtn.running ? Services.Theme.text : Services.Theme.bg; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: mainBtn.running ? mainBtn.runLabel
                            : panel.upd.readyToInstall ? "Installer — déjà téléchargé"
                            : "Tout mettre à jour"
                        color: mainBtn.running ? Services.Theme.text : Services.Theme.bg; font.pixelSize: 14; font.weight: Font.Bold
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                Text {
                    visible: mainBtn.running && panel.upd.installLast.length > 0
                    anchors.right: parent.right; anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 90)
                    text: panel.upd.installLast
                    color: Services.Theme.textDim; font.pixelSize: 11
                    elide: Text.ElideRight
                }
                MouseArea { id: allArea; anchors.fill: parent; hoverEnabled: true; cursorShape: mainBtn.running ? Qt.ArrowCursor : Qt.PointingHandCursor; enabled: !panel.upd.updateRunning; onClicked: panel.upd.runUpdate("all") }
            }

            // =====================================================================
            // Chaque onglet est construit à sa première ouverture, puis gardé tant
            // que le menu est ouvert (recherche et filtres conservés).
            // ONGLET 1 : MISES À JOUR
            // =====================================================================
            Loader {
                active: false
                visible: panel.tab === "updates"
                width: parent.width
                onVisibleChanged: if (visible) active = true
                Component.onCompleted: if (panel.tab === "updates") active = true
                sourceComponent: Component {
            Column {
                id: updTab
                width: parent.width
                spacing: 10
                property string picked: "all"
                // source vidée entre-temps (elle vient d'être mise à jour) : retour à "Tout"
                readonly property string filter: panel.upd.packages.some(p => p.source === picked) ? picked : "all"
                property bool rebootAsk: false
                property double rebootAskAt: 0   // un double-clic ne doit pas valoir confirmation
                // liée à l'état, pas lancée depuis le clic : armer recrée la liste des
                // alertes, donc détruit la ligne cliquée avant la fin de son code
                Timer { interval: 4000; running: updTab.rebootAsk; onTriggered: updTab.rebootAsk = false }
                readonly property var shown: filter === "all" ? panel.upd.packages : panel.upd.packages.filter(p => p.source === filter)

                // --- tout est à jour ---
                Components.GlassTile {
                    visible: panel.upd.count === 0 && !panel.upd.updateRunning && !panel.upd.hasError
                    width: parent.width; height: upToDate.implicitHeight; radius: Services.Theme.radius
                    Components.EmptyState {
                        id: upToDate
                        width: parent.width - 28; anchors.horizontalCenter: parent.horizontalCenter
                        icon: "󰗠"; tone: Services.Theme.success
                        title: panel.upd.checking ? "Vérification en cours…" : "Tout est à jour"
                        text: "Dernière mise à jour " + panel.ago(panel.upd.lastUpdate) + ".\nCherche un logiciel ou fais le tri dans les onglets d'à côté."
                    }
                }

                // --- téléchargement en arrière-plan (dépôts) ---
                Components.GlassTile {
                    id: dlCard
                    readonly property var u: panel.upd
                    visible: !u.updateRunning && u.repoCount > 0 && (u.dlFiles > 0 || u.prefetching)
                    width: parent.width
                    height: dlCol.implicitHeight + 24
                    radius: Services.Theme.radius

                    readonly property real frac: u.prefetching ? u.prefetchProgress
                        : u.dlTotalBytes > 0 ? (u.dlTotalBytes - u.dlRemainingBytes) / u.dlTotalBytes : 0
                    readonly property color tone: u.readyToInstall ? Services.Theme.success
                        : u.prefetchPaused === "error" ? Services.Theme.warning : root.hue
                    readonly property string pausedText: ({
                        metered: "En attente : connexion limitée",
                        game: "En attente : un jeu est lancé",
                        battery: "En attente : sur batterie (< 50 %)",
                        error: u.hasFakeroot ? "Échec du téléchargement — nouvel essai à la prochaine vérification" : "fakeroot manquant (paquet base-devel)",
                        off: "Téléchargement automatique désactivé",
                        held: "En pause"
                    })[u.prefetchPaused] ?? ""
                    readonly property string act: u.prefetching ? "pause" : (!u.readyToInstall && u.dlRemainingBytes > 0) ? "go" : ""

                    Column {
                        id: dlCol
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 8

                        Item {
                            width: parent.width; height: 30
                            Text {
                                id: dlIcon
                                anchors.verticalCenter: parent.verticalCenter
                                text: dlCard.u.readyToInstall ? "󰄬" : dlCard.u.prefetchPaused !== "" && !dlCard.u.prefetching ? "󰏤" : "󰇚"
                                font.pixelSize: 16; color: dlCard.tone
                            }
                            Column {
                                anchors.left: dlIcon.right; anchors.leftMargin: 10
                                anchors.right: dlAct.left; anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: dlCard.u.readyToInstall ? "Prêt à installer"
                                        : dlCard.u.prefetching ? "Téléchargement en arrière-plan"
                                        : dlCard.u.fmtBytes(dlCard.u.dlRemainingBytes) + " à télécharger"
                                    color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: dlCard.u.readyToInstall ? dlCard.u.fmtBytes(dlCard.u.dlTotalBytes) + " en cache" + (dlCard.u.aurCount > 0 ? " · l'AUR sera compilé à l'installation" : " · installation rapide")
                                        : dlCard.u.prefetching ? dlCard.u.fmtBytes(dlCard.u.prefetchDoneBytes) + " / " + dlCard.u.fmtBytes(dlCard.u._prefetchTarget)
                                                                 + (dlCard.u.prefetchSpeed > 0 ? "  ·  " + dlCard.u.fmtBytes(dlCard.u.prefetchSpeed) + "/s" : "")
                                                                 + (dlCard.u.prefetchSpeed > 1024 ? "  ·  ~" + Math.max(1, Math.ceil((dlCard.u._prefetchTarget - dlCard.u.prefetchDoneBytes) / dlCard.u.prefetchSpeed / 60)) + " min" : "")
                                        : dlCard.pausedText.length > 0 ? dlCard.pausedText
                                        : "Paquets des dépôts, sans rien installer"
                                    color: Services.Theme.textDim; font.pixelSize: 11
                                }
                            }
                            Rectangle {
                                id: dlAct
                                visible: dlCard.act !== ""
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                width: visible ? 30 : 0; height: 30; radius: Services.Theme.radiusS
                                color: dlActArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
                                Text {
                                    anchors.centerIn: parent
                                    text: dlCard.act === "pause" ? "󰏤" : "󰇚"
                                    font.pixelSize: 14; color: Services.Theme.text
                                }
                                MouseArea {
                                    id: dlActArea
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: dlCard.act === "pause" ? dlCard.u.cancelPrefetch(true) : dlCard.u.prefetchNow(true)
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width; height: 6; radius: 3
                            color: Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, 0.10)
                            Rectangle {
                                height: parent.height; radius: 3
                                width: parent.width * Math.max(0, Math.min(1, dlCard.frac))
                                color: dlCard.tone
                                Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                            }
                        }

                        Item {
                            width: parent.width; height: 24
                            Text {
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                text: "Télécharger automatiquement"
                                color: Services.Theme.textDim; font.pixelSize: 12
                            }
                            Components.Switch {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                tint: root.hue
                                on: Services.Store.updatesAutoDownload
                                onToggled: Services.Store.updatesAutoDownload = !Services.Store.updatesAutoDownload
                            }
                        }
                    }
                }

                // --- points d'attention (uniquement s'il y en a) ---
                Column {
                    width: parent.width
                    spacing: 6
                    visible: panel.upd.lastOpFailed || panel.upd.qtMismatch || panel.upd.rebootNeeded || panel.upd.hasError || panel.upd.pacnewCount > 0 || panel.upd.orphanCount > 0
                    Repeater {
                        model: [
                            { show: panel.upd.rebootNeeded, icon: "󰜉", text: updTab.rebootAsk ? "Clique encore pour redémarrer maintenant" : "Redémarre pour utiliser le nouveau noyau", c: Services.Theme.danger, act: "reboot" },
                            { show: panel.upd.lastOpFailed, icon: "󰀦", text: panel.upd.lastOpWhy !== "" ? panel.upd.lastOpWhy : panel.upd.lastOpTitle + " : annulée ou en erreur", c: Services.Theme.warning, act: "dismiss" },
                            { show: panel.upd.qtMismatch, icon: "󰀦", text: "Qt change sans quickshell : la barre peut planter", c: Services.Theme.warning, act: "" },
                            { show: panel.upd.repoError, icon: "󰀦", text: panel.upd.brokenRepos !== "" ? "Aucun miroir pour : " + panel.upd.brokenRepos : panel.upd.repoErrorText, c: Services.Theme.warning, act: "refresh" },
                            { show: panel.upd.aurError, icon: "󰀦", text: "AUR injoignable ou trop lent — réessayer", c: Services.Theme.warning, act: "refresh" },
                            { show: panel.upd.flatpakError, icon: "󰀦", text: "Flatpak injoignable — réessayer", c: Services.Theme.warning, act: "refresh" },
                            { show: panel.upd.pacnewCount > 0, icon: "󰈙", text: panel.plural(panel.upd.pacnewCount, "fichier .pacnew à fusionner", "fichiers .pacnew à fusionner") + (panel.upd.hasPacdiff ? "" : " (pacman-contrib absent)"), c: Services.Theme.warning, act: panel.upd.hasPacdiff ? "pacdiff" : "" },
                            { show: panel.upd.orphanCount > 0, icon: "󰩺", text: panel.plural(panel.upd.orphanCount, "paquet orphelin à supprimer", "paquets orphelins à supprimer"), c: Services.Theme.accent3, act: "orphans" }
                        ].filter(a => a.show)
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool clickable: modelData.act !== ""
                            visible: modelData.show
                            width: parent.width; height: visible ? 38 : 0; radius: Services.Theme.radiusS
                            color: panel.tint(modelData.c, alertArea.containsMouse && clickable ? 0.24 : 0.12)
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text {
                                id: alIcon
                                anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                text: modelData.icon; font.pixelSize: 14; color: modelData.c
                            }
                            Text {
                                anchors.left: alIcon.right; anchors.leftMargin: 10
                                anchors.right: alGo.left; anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.text; color: Services.Theme.text; font.pixelSize: 12; font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                            Text {
                                id: alGo
                                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                visible: clickable
                                text: modelData.act === "refresh" ? "Réessayer" : modelData.act === "reboot" ? (updTab.rebootAsk ? "Confirmer" : "Redémarrer") : modelData.act === "dismiss" ? "OK" : modelData.act === "pacdiff" ? "Fusionner" : "Nettoyer"
                                font.pixelSize: 11; font.weight: Font.Bold; color: modelData.c
                            }
                            MouseArea {
                                id: alertArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: clickable && !panel.upd.updateRunning
                                cursorShape: clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    if (modelData.act === "refresh") panel.upd.refresh();
                                    else if (modelData.act === "dismiss") panel.upd.lastOpFailed = false;
                                    else if (modelData.act === "reboot") {
                                        if (!updTab.rebootAsk) { updTab.rebootAskAt = Date.now(); updTab.rebootAsk = true; }
                                        else if (Date.now() - updTab.rebootAskAt > 500) Quickshell.execDetached(["systemctl", "reboot"]);
                                    }
                                    else if (modelData.act === "pacdiff") panel.upd.runPacdiff();
                                    else if (modelData.act === "orphans") panel.upd.removeOrphans();
                                }
                            }
                        }
                    }
                }

                // --- liste des mises à jour, filtrable par source ---
                Components.GlassTile {
                    visible: panel.upd.count > 0
                    width: parent.width
                    height: updListCol.implicitHeight + 20
                    radius: Services.Theme.radius

                    Column {
                        id: updListCol
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 8

                        // filtres : uniquement s'il y a plusieurs sources
                        Row {
                            id: updFilters
                            width: parent.width
                            spacing: 6
                            readonly property var items: [
                                { id: "all", label: "Tout", n: panel.upd.count },
                                { id: "repo", label: "Dépôts", n: panel.upd.repoCount },
                                { id: "aur", label: "AUR", n: panel.upd.aurCount },
                                { id: "flatpak", label: "Flatpak", n: panel.upd.flatpakCount }
                            ].filter(t => t.id === "all" || t.n > 0)
                            visible: items.length > 2
                            Repeater {
                                model: updFilters.items
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool sel: updTab.filter === modelData.id
                                    readonly property color c: modelData.id === "all" ? root.hue : panel.srcColor(modelData.id)
                                    width: (updFilters.width - 6 * (updFilters.items.length - 1)) / updFilters.items.length
                                    height: 30; radius: Services.Theme.radiusS
                                    color: sel ? panel.tint(c, 0.25) : fArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
                                    border.width: sel ? 1 : 0; border.color: c
                                    Row {
                                        anchors.centerIn: parent; spacing: 5
                                        Text { text: modelData.label; font.pixelSize: 11; font.weight: Font.Bold; color: sel ? c : Services.Theme.text }
                                        Text { text: modelData.n; font.pixelSize: 11; font.weight: Font.Bold; color: c }
                                    }
                                    MouseArea { id: fArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: updTab.picked = modelData.id }
                                }
                            }
                        }

                        ListView {
                            width: parent.width
                            height: Math.min(contentHeight, 260)
                            clip: true
                            interactive: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            reuseItems: true
                            model: updTab.shown
                            delegate: Rectangle {
                                id: pkgRow
                                required property var modelData
                                readonly property bool crit: panel.upd.isCritical(modelData.name) === 1
                                width: ListView.view.width - 6; height: 34; radius: Services.Theme.radiusS
                                color: pkgArea.containsMouse ? Services.Theme.bgAlt : "transparent"

                                Rectangle {
                                    id: srcDot
                                    anchors.left: parent.left; anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 8; height: 8; radius: 4
                                    color: panel.srcColor(pkgRow.modelData.source)
                                }
                                Text {
                                    id: pkgName
                                    anchors.left: srcDot.right; anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, 150)
                                    text: pkgRow.modelData.name
                                    color: Services.Theme.text
                                    font.pixelSize: 13; font.weight: pkgRow.crit ? Font.Bold : Font.Medium
                                    elide: Text.ElideRight
                                }
                                Components.PkgTag {
                                    id: critTag
                                    visible: pkgRow.crit
                                    anchors.left: pkgName.right; anchors.leftMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    label: "système"; tone: Services.Theme.warning
                                }
                                Text {
                                    anchors.left: pkgRow.crit ? critTag.right : pkgName.right; anchors.leftMargin: 8
                                    anchors.right: parent.right; anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.StyledText
                                    text: (pkgRow.modelData.oldVer ? "<font color='" + Services.Theme.textDim + "'>" + panel.esc(pkgRow.modelData.oldVer) + "</font>&nbsp;&nbsp;󰁔&nbsp;&nbsp;" : "")
                                        + "<font color='" + Services.Theme.success + "'>" + panel.esc(pkgRow.modelData.newVer) + "</font>"
                                    color: Services.Theme.textDim   // la flèche
                                    font.pixelSize: 11
                                    elide: Text.ElideMiddle
                                    horizontalAlignment: Text.AlignRight
                                }
                                MouseArea {
                                    id: pkgArea; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Qt.openUrlExternally(Services.PkgManager.pageUrl(pkgRow.modelData))
                                }
                            }
                        }

                        // mettre à jour une seule source
                        Components.SoftButton {
                            visible: updTab.filter !== "all"
                            width: parent.width
                            icon: "󰚰"
                            label: "Mettre à jour " + (updTab.filter === "aur" ? "l'AUR" : updTab.filter === "flatpak" ? "Flatpak" : "les dépôts") + " seulement"
                            tone: panel.srcColor(updTab.filter)
                            enabledBtn: !panel.upd.updateRunning
                            onActivated: panel.upd.runUpdate(updTab.filter)
                        }
                    }
                }

                // --- miroirs à jour, puis mise à jour (CachyOS) ---
                // visible même sans mise à jour : un miroir en retard peut en cacher
                Components.SoftButton {
                    visible: panel.upd.hasRateMirrors
                    width: parent.width
                    icon: "󰓅"
                    label: "Choisir des miroirs à jour, puis mettre à jour"
                    tone: root.hue
                    enabledBtn: !panel.upd.updateRunning
                    onActivated: panel.upd.runUpdate("mirrors")
                }

                // --- le shell lui-même (dépôt git) ---
                Components.GlassTile {
                    id: shellCard
                    readonly property var s: Services.ShellUpdate
                    readonly property bool alert: s.bad || s.failed || s.conflicts > 0 || (s.behind > 0 && s.ahead > 0)
                    visible: s.available
                    width: parent.width
                    height: shellCol.implicitHeight + 24
                    Column {
                        id: shellCol
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 8
                        Item {
                            width: parent.width; height: shellTxt.implicitHeight
                            Text {
                                id: shellIcon
                                anchors.verticalCenter: parent.verticalCenter
                                text: shellCard.alert ? "󰀦" : shellCard.s.behind > 0 ? "󰚰" : "󰊢"
                                font.pixelSize: 16
                                color: shellCard.alert ? Services.Theme.warning : root.hue
                            }
                            Column {
                                id: shellTxt
                                anchors.left: shellIcon.right; anchors.leftMargin: 10
                                anchors.right: parent.right
                                spacing: 1
                                Text { text: "LumiShell"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold }
                                Text {
                                    width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                    text: shellCard.s.status
                                    color: Services.Theme.textDim; font.pixelSize: 11
                                }
                            }
                        }
                        Components.SoftButton {
                            visible: shellCard.s.canApply
                            width: parent.width
                            icon: "󰚰"; label: "Mettre à jour le shell"
                            tone: root.hue
                            enabledBtn: !panel.upd.updateRunning
                            onActivated: { Services.PopupManager.close(); Services.ShellUpdate.apply(); }
                        }
                        Item {
                            width: parent.width; height: 24
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Mettre à jour automatiquement"
                                color: Services.Theme.textDim; font.pixelSize: 12
                            }
                            Components.Switch {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                tint: root.hue
                                on: Services.Store.shellAutoUpdate
                                onToggled: Services.Store.shellAutoUpdate = !Services.Store.shellAutoUpdate
                            }
                        }
                    }
                }

                // --- news Arch ---
                Components.GlassTile {
                    visible: panel.upd.news.length > 0
                    width: parent.width
                    height: newsCol.implicitHeight + 20
                    radius: Services.Theme.radius
                    color: Services.Theme.tileColor
                    Column {
                        id: newsCol
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 2
                        Row {
                            spacing: 6; leftPadding: 4; bottomPadding: 2
                            Text { text: "󰎕"; font.pixelSize: 13; color: panel.upd.hasRecentNews ? Services.Theme.warning : Services.Theme.textDim }
                            Text {
                                text: panel.upd.hasRecentNews ? "News Arch — à lire avant de mettre à jour" : "News Arch"
                                color: panel.upd.hasRecentNews ? Services.Theme.warning : Services.Theme.textDim
                                font.pixelSize: 12; font.weight: Font.Bold
                            }
                        }
                        Components.SoftButton {
                            visible: panel.upd.hasRecentNews
                            width: parent.width
                            icon: "󰄬"; label: "Marquer comme lu"
                            tone: Services.Theme.warning
                            onActivated: panel.upd.markNewsRead()
                        }
                        Repeater {
                            model: panel.upd.news
                            delegate: Rectangle {
                                required property var modelData
                                width: parent.width; height: 26; radius: Services.Theme.radiusS
                                color: newsArea.containsMouse ? panel.tint(Services.Theme.text, 0.06) : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Row {
                                    anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 8
                                    Text {
                                        text: panel.shortDate(modelData.date)
                                        color: modelData.recent ? Services.Theme.warning : Services.Theme.textDim
                                        font.pixelSize: 11; font.weight: modelData.recent ? Font.Bold : Font.Medium; width: 34
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: modelData.title
                                        color: Services.Theme.text; font.pixelSize: 12
                                        width: parent.width - 42; elide: Text.ElideRight
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                                MouseArea { id: newsArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (/^https:\/\//.test(modelData.link)) Qt.openUrlExternally(modelData.link) }
                            }
                        }
                    }
                }

                Text {
                    visible: panel.upd.count > 0
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    readonly property bool stale: !!panel.upd.lastUpdate && (Date.now() - panel.upd.lastUpdate.getTime()) > 14 * 86400000
                    color: stale ? Services.Theme.warning : Services.Theme.textDim; font.pixelSize: 11
                    text: "Dernière mise à jour : " + panel.ago(panel.upd.lastUpdate) + (stale ? " — pense à mettre à jour" : "")
                }
            }
                }
            }

            // =====================================================================
            // ONGLET 2 : CHERCHER / INSTALLER
            // =====================================================================
            Loader {
                active: false
                visible: panel.tab === "search"
                width: parent.width
                onVisibleChanged: if (visible) active = true
                Component.onCompleted: if (panel.tab === "search") active = true
                sourceComponent: Component {
            Column {
                id: searchTab
                width: parent.width
                spacing: 10
                readonly property bool hasQuery: panel.ps.query.length >= 2
                // Requête et installeur qui ont produit la liste affichée : pendant la
                // frappe, elle montre encore les résultats de la recherche précédente.
                readonly property string wanted: panel.ps.installer + "\n" + panel.ps.query
                property string resultsFor: ""
                Connections {
                    target: panel.ps
                    function onResultsChanged() { searchTab.resultsFor = searchTab.wanted; }
                }
                function install(pkg) {
                    if (searchTab.resultsFor === searchTab.wanted && !panel.upd.updateRunning) panel.ps.install(pkg);
                }
                readonly property var installerInfo: ({
                    pacman: "Dépôts officiels",
                    paru: "Dépôts officiels + AUR",
                    yay: "Dépôts officiels + AUR",
                    flatpak: "Applications Flathub, isolées du système"
                })
                onVisibleChanged: if (visible) Qt.callLater(searchField.focusField)
                Component.onCompleted: {
                    if (!panel.ps.searching) resultsFor = wanted;
                    Qt.callLater(searchField.focusField);
                }

                Components.GlassTile {
                    width: parent.width
                    height: searchHead.implicitHeight + 24
                    radius: Services.Theme.radius
                    Column {
                        id: searchHead
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 8

                        Item {
                            width: parent.width; height: 16
                            Text { text: "Installer avec"; font.pixelSize: 11; font.weight: Font.Bold; color: Services.Theme.textDim; anchors.verticalCenter: parent.verticalCenter }
                            Text {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                text: searchTab.installerInfo[panel.ps.installer] ?? ""
                                font.pixelSize: 11; color: Services.Theme.textDim
                            }
                        }
                        Components.ChipRow {
                            width: parent.width
                            model: panel.ps.installers.map(i => ({ id: i, label: i }))
                            current: panel.ps.installer
                            onPicked: which => panel.ps.setInstaller(which)
                        }
                        Components.SearchField {
                            id: searchField
                            width: parent.width
                            tone: root.hue
                            busy: panel.ps.searching
                            Component.onCompleted: text = panel.ps.query
                            placeholder: "Nom ou description du paquet…"
                            onEdited: t => panel.ps.search(t)
                            onAccepted: {
                                const r = panel.ps.results;
                                if (r.length > 0 && !r[0].installed) searchTab.install(r[0]);
                            }
                        }
                    }
                }

                Repeater {
                    model: searchTab.hasQuery ? panel.ps.errors : []
                    delegate: Rectangle {
                        required property var modelData
                        width: searchTab.width; height: errT.implicitHeight + 16; radius: Services.Theme.radiusS
                        color: panel.tint(Services.Theme.warning, 0.12)
                        Text {
                            id: errT
                            anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12; anchors.rightMargin: 12
                            text: "󰀦  " + modelData
                            color: Services.Theme.warning; font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                Text {
                    visible: searchTab.hasQuery && panel.ps.searching && panel.ps.results.length === 0
                    width: parent.width; topPadding: 10; bottomPadding: 10
                    horizontalAlignment: Text.AlignHCenter
                    text: "Recherche avec " + panel.ps.installer + "…"
                    color: Services.Theme.textDim; font.pixelSize: 12
                }
                // état vide : rien tapé / aucun résultat
                Components.EmptyState {
                    visible: !searchTab.hasQuery || (!panel.ps.searching && panel.ps.results.length === 0 && panel.ps.errors.length === 0)
                    width: parent.width
                    icon: searchTab.hasQuery ? "󰍉" : "󰏗"
                    title: searchTab.hasQuery ? "Aucun paquet trouvé" : "Trouver un logiciel"
                    text: searchTab.hasQuery ? "Essaie un autre mot, ou un autre installeur."
                        : "Tape au moins 2 lettres. Clique sur un résultat pour voir sa page, sur 󰏗  pour l'installer — ou Entrée pour installer le premier."
                }

                Components.GlassTile {
                    visible: searchTab.hasQuery && panel.ps.results.length > 0
                    width: parent.width
                    height: resList.height + 16 + (truncT.visible ? truncT.height + 4 : 0)
                    radius: Services.Theme.radius

                    ListView {
                        id: resList
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 8
                        height: Math.min(contentHeight, 300)
                        clip: true
                        interactive: contentHeight > height
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        reuseItems: true
                        model: panel.ps.results
                        delegate: Rectangle {
                            id: resRow
                            required property var modelData
                            // flatpak : desc = "Nom — description" -> titre lisible, l'ID passe en second
                            readonly property bool isFlat: modelData.source === "flatpak"
                            readonly property int sep: modelData.desc.indexOf(" — ")
                            readonly property string title: isFlat && sep > 0 ? modelData.desc.slice(0, sep) : modelData.name
                            readonly property string sub: isFlat ? modelData.name + "  ·  " + modelData.version + (sep > 0 ? "  ·  " + modelData.desc.slice(sep + 3) : "")
                                                         : modelData.version + (modelData.desc ? "  ·  " + modelData.desc : "")
                            width: ListView.view.width - 6; height: 48; radius: Services.Theme.radiusS
                            color: resArea.containsMouse ? Services.Theme.bgAlt : "transparent"

                            MouseArea {
                                id: resArea; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Qt.openUrlExternally(panel.ps.pageUrl(resRow.modelData))
                            }
                            Rectangle {
                                id: resDot
                                anchors.left: parent.left; anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8; height: 8; radius: 4
                                color: panel.srcColor(resRow.modelData.source)
                            }
                            Column {
                                anchors.left: resDot.right; anchors.leftMargin: 10
                                anchors.right: resBtn.left; anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Row {
                                    width: parent.width
                                    spacing: 6
                                    Text {
                                        id: resName
                                        width: Math.min(implicitWidth, parent.width - resTags.width - 6)
                                        elide: Text.ElideRight
                                        text: resRow.title
                                        color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                    }
                                    Row {
                                        id: resTags
                                        spacing: 4
                                        anchors.verticalCenter: resName.verticalCenter
                                        Components.PkgTag {
                                            visible: !resRow.isFlat
                                            label: resRow.modelData.source === "repo" ? resRow.modelData.remote : panel.srcLabel(resRow.modelData.source)
                                            tone: panel.srcColor(resRow.modelData.source)
                                        }
                                        Components.PkgTag { visible: resRow.modelData.outOfDate; label: "périmé"; tone: Services.Theme.warning }
                                    }
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: resRow.sub
                                    color: Services.Theme.textDim; font.pixelSize: 11
                                }
                            }
                            // déjà installé : pastille ; sinon bouton "Installer"
                            Components.SoftButton {
                                id: resBtn
                                anchors.right: parent.right; anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                readonly property bool inst: resRow.modelData.installed
                                icon: inst ? "󰄬" : "󰏗"
                                label: inst ? "Installé" : ""
                                width: inst ? implicitWidth : 36
                                tone: inst ? Services.Theme.success : root.hue
                                filled: !inst && resArea.containsMouse
                                enabledBtn: !inst && !panel.upd.updateRunning
                                onActivated: searchTab.install(resRow.modelData)
                            }
                        }
                    }
                    Text {
                        id: truncT
                        visible: panel.ps.truncated
                        anchors.top: resList.bottom; anchors.topMargin: 4
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: panel.ps.maxResults + " premiers résultats — précise la recherche"
                        color: Services.Theme.textDim; font.pixelSize: 11
                    }
                }
            }
                }
            }

            // =====================================================================
            // ONGLET 3 : PAQUETS INSTALLÉS
            // =====================================================================
            Loader {
                active: false
                visible: panel.tab === "installed"
                width: parent.width
                onVisibleChanged: if (visible) active = true
                Component.onCompleted: if (panel.tab === "installed") active = true
                sourceComponent: Component {
            Column {
                id: instTab
                width: parent.width
                spacing: 10

                property string filter: "explicit"   // explicit | deps | aur | flatpak | all
                property string sort: "name"         // name | size | date
                property string query: ""
                property string expanded: ""         // source:nom de la ligne dépliée
                property string confirm: ""          // idem, en attente de confirmation de désinstallation
                property double confirmAt: 0         // un double-clic ne vaut pas confirmation
                Timer { id: confirmReset; interval: 4000; onTriggered: instTab.confirm = "" }

                readonly property var shown: {
                    const q = query.trim().toLowerCase();
                    const f = filter;
                    let list = panel.pm.packages.filter(p =>
                        (f === "all" || (f === "flatpak" ? p.source === "flatpak"
                                      : f === "aur" ? p.source === "aur"
                                      : f === "deps" ? p.source !== "flatpak" && !p.explicit
                                      : p.explicit))
                        && (q === "" || p.search.indexOf(q) >= 0));
                    if (sort === "size") list.sort((a, b) => b.size - a.size);
                    else if (sort === "date") list.sort((a, b) => b.date - a.date);
                    // déjà trié par nom dans PkgManager (et sort() est stable)
                    return list;
                }
                readonly property real shownSize: shown.reduce((s, p) => s + p.size, 0)
                function key(p) { return p.source + ":" + p.name; }

                onVisibleChanged: if (visible) Qt.callLater(instField.focusField)
                Component.onCompleted: Qt.callLater(instField.focusField)

                Components.GlassTile {
                    width: parent.width
                    height: instHead.implicitHeight + 24
                    radius: Services.Theme.radius
                    Column {
                        id: instHead
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 8

                        Components.SearchField {
                            id: instField
                            width: parent.width
                            tone: root.hue
                            busy: panel.pm.loading
                            Component.onCompleted: text = instTab.query
                            placeholder: "Filtrer les " + panel.pm.packages.length + " paquets installés…"
                            onEdited: t => instTab.query = t
                        }

                        // filtres
                        Flow {
                            id: instFilters
                            width: parent.width
                            spacing: 6
                            readonly property var items: [
                                { id: "explicit", label: "Les miens", n: panel.pm.explicitCount, tip: "installés par toi" },
                                { id: "deps", label: "Dépendances", n: panel.pm.depCount },
                                { id: "aur", label: "AUR", n: panel.pm.aurCount },
                                { id: "flatpak", label: "Flatpak", n: panel.pm.flatpakCount },
                                { id: "all", label: "Tout", n: panel.pm.packages.length }
                            ].filter(t => t.n > 0 || t.id === "explicit")
                            Repeater {
                                model: instFilters.items
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool sel: instTab.filter === modelData.id
                                    readonly property color c: modelData.id === "aur" || modelData.id === "flatpak" ? panel.srcColor(modelData.id) : root.hue
                                    width: ifRow.implicitWidth + 18; height: 28; radius: Services.Theme.radiusS
                                    color: sel ? panel.tint(c, 0.25) : ifArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
                                    border.width: sel ? 1 : 0; border.color: c
                                    Row {
                                        id: ifRow
                                        anchors.centerIn: parent; spacing: 5
                                        Text { text: modelData.label; font.pixelSize: 11; font.weight: Font.Bold; color: sel ? c : Services.Theme.text }
                                        Text { text: modelData.n; font.pixelSize: 11; color: sel ? c : Services.Theme.textDim }
                                    }
                                    MouseArea {
                                        id: ifArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { instTab.filter = modelData.id; instTab.expanded = ""; }
                                    }
                                }
                            }
                        }

                        // résumé + tri
                        Item {
                            width: parent.width; height: 20
                            Text {
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                text: panel.pm.loading && panel.pm.packages.length === 0 ? "Chargement…"
                                    : panel.plural(instTab.shown.length, "paquet", "paquets") + "  ·  " + panel.upd.fmtBytes(instTab.shownSize)
                                color: Services.Theme.textDim; font.pixelSize: 11
                            }
                            Row {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    model: [{ id: "name", label: "A–Z" }, { id: "size", label: "Taille" }, { id: "date", label: "Récents" }]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool sel: instTab.sort === modelData.id
                                        width: sortT.implicitWidth + 14; height: 20; radius: Services.Theme.radiusS
                                        color: sel ? Services.Theme.surfaceHi : sortArea.containsMouse ? Services.Theme.bgAlt : "transparent"
                                        Text { id: sortT; anchors.centerIn: parent; text: modelData.label; font.pixelSize: 11; font.weight: sel ? Font.Bold : Font.Normal; color: sel ? Services.Theme.text : Services.Theme.textDim }
                                        MouseArea { id: sortArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: instTab.sort = modelData.id }
                                    }
                                }
                            }
                        }
                    }
                }

                Components.EmptyState {
                    visible: !panel.pm.loading && instTab.shown.length === 0
                    width: parent.width
                    icon: "󰏗"
                    title: "Aucun paquet"
                    text: instTab.query.length > 0 ? "Rien ne correspond à « " + instTab.query + " » dans ce filtre." : ""
                }

                Components.GlassTile {
                    visible: instTab.shown.length > 0
                    width: parent.width
                    height: instList.height + 16
                    radius: Services.Theme.radius

                    ListView {
                        id: instList
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 8
                        height: Math.min(contentHeight, 340)
                        clip: true
                        interactive: contentHeight > height
                        boundsBehavior: Flickable.StopAtBounds
                        reuseItems: true
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        model: instTab.shown
                        delegate: Rectangle {
                            id: ir
                            required property var modelData
                            readonly property string k: instTab.key(modelData)
                            readonly property bool open: instTab.expanded === k
                            readonly property bool isFlat: modelData.source === "flatpak"
                            readonly property bool core: !isFlat && panel.pm.isCore(modelData.name)
                            readonly property bool blocked: !isFlat && modelData.requiredBy > 0
                            width: ListView.view.width - 6
                            height: open ? 44 + details.implicitHeight + 10 : 44
                            radius: Services.Theme.radiusS
                            color: open ? Services.Theme.bgAlt : irArea.containsMouse ? panel.tint(Services.Theme.text, 0.04) : "transparent"
                            clip: true
                            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            MouseArea {
                                id: irArea
                                width: parent.width; height: 44
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { instTab.expanded = ir.open ? "" : ir.k; instTab.confirm = ""; }
                            }
                            Rectangle {
                                id: irDot
                                x: 8; y: 22 - height / 2
                                width: 8; height: 8; radius: 4
                                color: panel.srcColor(ir.modelData.source)
                            }
                            Column {
                                x: irDot.x + 18; y: 7
                                width: irSize.x - x - 8
                                spacing: 2
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: ir.modelData.name
                                    color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: ir.open ? ir.modelData.version : ir.modelData.desc || ir.modelData.version
                                    color: Services.Theme.textDim; font.pixelSize: 11
                                }
                            }
                            Text {
                                id: irSize
                                x: irChev.x - width - 8; y: 22 - height / 2
                                text: ir.modelData.size > 0 ? panel.upd.fmtBytes(ir.modelData.size) : ""
                                color: Services.Theme.textDim; font.pixelSize: 11
                            }
                            Text {
                                id: irChev
                                x: parent.width - width - 10; y: 22 - height / 2
                                text: "󰅀"; font.pixelSize: 13
                                color: Services.Theme.textDim
                                rotation: ir.open ? 180 : 0
                                Behavior on rotation { NumberAnimation { duration: 160 } }
                            }

                            // --- détails + actions ---
                            Column {
                                id: details
                                visible: ir.open
                                x: 12; y: 46
                                width: parent.width - 24
                                spacing: 8

                                Text {
                                    visible: ir.modelData.desc !== ""
                                    width: parent.width; wrapMode: Text.WordWrap
                                    text: ir.modelData.desc
                                    color: Services.Theme.text; font.pixelSize: 12
                                }
                                Flow {
                                    width: parent.width; spacing: 4
                                    Components.PkgTag { label: ir.isFlat ? "Flatpak · " + (ir.modelData.installation === "user" ? "utilisateur" : "système") : panel.srcLabel(ir.modelData.source); tone: panel.srcColor(ir.modelData.source) }
                                    Components.PkgTag { visible: !ir.isFlat; label: ir.modelData.explicit ? "installé par toi" : "dépendance"; tone: ir.modelData.explicit ? root.hue : Services.Theme.textDim }
                                    Components.PkgTag { visible: ir.modelData.date > 0; label: "depuis le " + Qt.formatDate(new Date(ir.modelData.date), "dd/MM/yyyy"); tone: Services.Theme.textDim }
                                    Components.PkgTag { visible: ir.blocked; label: "requis par " + panel.plural(ir.modelData.requiredBy, "paquet", "paquets"); tone: Services.Theme.accent3 }
                                    Components.PkgTag { visible: ir.core; label: "paquet système"; tone: Services.Theme.danger }
                                }
                                Text {
                                    visible: ir.blocked || ir.core
                                    width: parent.width; wrapMode: Text.WordWrap
                                    font.pixelSize: 11
                                    color: ir.core ? Services.Theme.danger : Services.Theme.textDim
                                    text: ir.core ? "Essentiel au système : le retirer peut l'empêcher de démarrer. Le menu ne le propose pas."
                                        : "D'autres paquets en ont besoin : retire-les d'abord (pacman refusera sinon)."
                                }
                                Row {
                                    id: actRow
                                    width: parent.width
                                    spacing: 6
                                    bottomPadding: 2
                                    readonly property int wide: (garderBtn.visible ? 1 : 0) + (rmBtn.visible ? 1 : 0)
                                    readonly property real wideW: wide > 0 ? (width - 36 - spacing * wide) / wide : 0
                                    Components.SoftButton {
                                        width: 36
                                        icon: "󰖟"
                                        tone: Services.Theme.text
                                        onActivated: Qt.openUrlExternally(panel.pm.pageUrl(ir.modelData))
                                    }
                                    // dépendance qu'on veut garder même quand plus rien ne l'utilise
                                    // (sinon elle partira avec le nettoyage des orphelins)
                                    Components.SoftButton {
                                        id: garderBtn
                                        visible: !ir.isFlat && !ir.modelData.explicit
                                        width: actRow.wideW
                                        icon: "󰐃"; label: "Garder"
                                        tone: Services.Theme.accent3
                                        enabledBtn: !panel.upd.updateRunning
                                        onActivated: panel.pm.setExplicit(ir.modelData, true)
                                    }
                                    Components.SoftButton {
                                        id: rmBtn
                                        readonly property bool asking: instTab.confirm === ir.k
                                        visible: !ir.blocked && !ir.core
                                        width: actRow.wideW
                                        icon: "󰆴"
                                        label: asking ? "Confirmer la désinstallation" : "Désinstaller"
                                        tone: Services.Theme.danger
                                        filled: asking
                                        enabledBtn: !panel.upd.updateRunning
                                        onActivated: {
                                            if (!asking) { instTab.confirm = ir.k; instTab.confirmAt = Date.now(); confirmReset.restart(); }
                                            else if (Date.now() - instTab.confirmAt > 500) { instTab.confirm = ""; panel.pm.remove(ir.modelData); }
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
        }
    }
}
