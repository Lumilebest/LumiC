import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
Item {
    id: root
    implicitHeight: col.implicitHeight

    readonly property bool hasSwap: Services.SystemStats.swapTotalGB > 0.1
    readonly property real total: Math.max(Services.SystemStats.ramTotalGB, 0.01)
    readonly property real swapLoad: Services.SystemStats.swapTotalGB > 0 ? Services.SystemStats.swapUsedGB / Services.SystemStats.swapTotalGB : 0
    readonly property real maxProcMem: {
        let m = 0.01;
        for (const p of Services.SystemStats.topMemProcesses) if (p.memGB > m) m = p.memGB;
        return m;
    }
    readonly property real peak: {
        let m = 0;
        for (const v of Services.SystemStats.ramHistory) if (v > m) m = v;
        return m;
    }

    function loadColor(v) {
        return v >= 0.85 ? Services.Theme.danger : v >= 0.6 ? Services.Theme.warning : Services.Theme.popupAccent;
    }
    Components.ProcKiller { id: killer }
    function fmt(gb) { return gb.toFixed(1) + " Go"; }
    function pct(v) { return Math.round(v * 100) + "%"; }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 10

        Components.PanelHeader {
            kicker: "Mémoire"
            title: root.fmt(Services.SystemStats.ramUsedGB) + " sur " + root.total.toFixed(0)
        }

        // --- Diagnostic : ce qui ne marche pas / n'est pas normal ---
        Components.HintBanner {
            visible: Services.SystemStats.ramLoad >= 0.9
            critical: Services.SystemStats.ramLoad >= 0.95
            title: "Mémoire presque saturée (" + root.pct(Services.SystemStats.ramLoad) + ")"
            text: root.hasSwap ? "Ferme les applications les plus gourmandes (liste plus bas) : le swap ralentit le système."
                               : "Aucun swap n'est configuré : le système risque de tuer des applications. Ferme les plus gourmandes (liste plus bas) ou ajoute du swap compressé :"
            command: root.hasSwap ? "" : "sudo pacman -S zram-generator"
        }
        Components.HintBanner {
            visible: root.hasSwap && root.swapLoad >= 0.9
            title: "Swap presque plein (" + root.pct(root.swapLoad) + ")"
            text: "La mémoire est sous forte pression, ferme des applications."
        }
        Components.HintBanner {
            visible: Services.SystemStats.lacks("free") || (Services.SystemStats.warmedUp && Services.SystemStats.ramTotalGB <= 0)
            critical: true
            title: "Impossible de lire la mémoire"
            text: "La commande free est introuvable :"
            command: "sudo pacman -S procps-ng"
        }
        Components.HintBanner {
            visible: Services.SystemStats.lacks("ps")
            title: "Liste des consommateurs indisponible"
            text: "La commande ps est introuvable :"
            command: "sudo pacman -S procps-ng"
        }

        // --- Occupation en direct ---
        Components.GlassTile {
            width: parent.width
            height: 112 + 28
            radius: Services.Theme.radius

            Row {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 16

                Components.LoadGauge {
                    id: ring
                    size: 112
                    value: Services.SystemStats.ramLoad
                    color: root.loadColor(Services.SystemStats.ramLoad)
                    text: Math.round(Services.SystemStats.ramLoad * 100) + "%"
                    label: "Utilisée"
                }

                Column {
                    width: parent.width - ring.width - 16
                    height: parent.height
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 14
                        Text {
                            text: "Dernières 2 min"
                            color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold
                        }
                        Text {
                            anchors.right: parent.right
                            text: "pic " + root.pct(root.peak)
                            color: root.loadColor(root.peak); font.pixelSize: 11; font.weight: Font.Bold
                        }
                    }

                    Components.Sparkline {
                        width: parent.width
                        height: 54
                        values: Services.SystemStats.ramHistory
                        color: root.loadColor(Services.SystemStats.ramLoad)
                    }

                    Row {
                        width: parent.width
                        spacing: 10

                        Column {
                            width: (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Utilisée"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: root.fmt(Services.SystemStats.ramUsedGB)
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                elide: Text.ElideRight; width: parent.width
                            }
                        }
                        Column {
                            width: (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Disponible"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: root.fmt(Services.SystemStats.ramAvailGB)
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                elide: Text.ElideRight; width: parent.width
                            }
                        }
                    }
                }
            }
        }

        // --- Répartition et swap : deux cartes côte à côte ---
        Row {
            id: metrics
            width: parent.width
            spacing: 10
            readonly property real cardW: (width - spacing) / 2
            readonly property real cardH: Math.max(memCol.implicitHeight, swapCol.implicitHeight) + 28

            Components.GlassTile {
                width: metrics.cardW
                height: metrics.cardH
                radius: Services.Theme.radius

                Column {
                    id: memCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Row {
                        spacing: 8
                        Components.PanelIcon { size: 24; icon: "󰍛"; color: root.loadColor(Services.SystemStats.ramLoad); anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Répartition"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Disponible"
                        value: root.fmt(Services.SystemStats.ramAvailGB)
                        valueColor: Services.Theme.popupAccent
                        bar: Services.SystemStats.ramAvailGB / root.total
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Cache"
                        value: root.fmt(Services.SystemStats.ramCacheGB)
                        valueColor: Services.Theme.popupAccent
                        bar: Services.SystemStats.ramCacheGB / root.total
                    }
                }
            }

            Components.GlassTile {
                width: metrics.cardW
                height: metrics.cardH
                radius: Services.Theme.radius

                Column {
                    id: swapCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Row {
                        spacing: 8
                        Components.PanelIcon { size: 24; icon: "󰾴"; color: Services.Theme.textDim; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Swap"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Utilisé"
                        value: root.hasSwap ? root.fmt(Services.SystemStats.swapUsedGB) : "--"
                        valueColor: root.loadColor(root.swapLoad)
                        bar: root.hasSwap ? root.swapLoad : 0
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Total"
                        value: root.hasSwap ? root.fmt(Services.SystemStats.swapTotalGB) : "Aucun"
                    }
                }
            }
        }

        // --- Plus gros consommateurs ---
        Components.GlassCard {
            width: parent.width
            height: memColumn.implicitHeight + 28
            radius: Services.Theme.radius
            elevated: false
            borderOpacity: 0.14

            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Column {
                id: memColumn
                anchors.fill: parent
                anchors.margins: 14
                spacing: 4

                Item {
                    width: parent.width
                    height: 22
                    Text { text: "Plus gros consommateurs"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold }
                    Text { anchors.right: parent.right; text: "mémoire résidente"; color: Services.Theme.textDim; font.pixelSize: 11 }
                }

                Text {
                    visible: Services.SystemStats.topMemProcesses.length === 0
                    text: "Mesure en cours…"
                    color: Services.Theme.textDim; font.pixelSize: 12
                    topPadding: 6; bottomPadding: 6
                }

                Repeater {
                    // modèle = nombre de lignes : les délégués sont conservés et juste
                    // mis à jour quand la liste est rafraîchie (au lieu d'être tous
                    // détruits/recréés toutes les quelques secondes -> clignotement,
                    // survol perdu, animations de largeur jamais jouées).
                    model: (Services.SystemStats.topMemProcesses || []).length
                    delegate: Components.ProcRow {
                        required property int index
                        readonly property var modelData: { const l = Services.SystemStats.topMemProcesses || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                        width: memColumn.width
                        name: modelData.app || modelData.name
                        sub: (modelData.app && modelData.app !== modelData.name ? modelData.name + " · " : "") + "PID " + modelData.pid
                        valueText: modelData.memGB.toFixed(2) + " Go"
                        accent: Services.Theme.popupAccent
                        fraction: modelData.memGB / root.maxProcMem
                        killable: killer.killable(modelData)
                        killArmed: killer.armedPid === String(modelData.pid)
                        onKillRequested: killer.request(modelData.pid)
                    }
                }
            }
        }

        Components.HintBanner {
            visible: Services.SystemStats.lacks("btop")
            title: "btop n'est pas installé"
            text: "Le bouton ci-dessous ouvre le moniteur GNOME à la place. Pour avoir btop :"
            command: "sudo pacman -S btop"
        }

        Components.ActionTile {
            width: parent.width
            icon: "󰄪"
            label: "Moniteur système"
            command: ["sh","-c","for t in kitty foot alacritty wezterm; do command -v $t >/dev/null 2>&1 || continue; case $t in foot) exec foot btop;; wezterm) exec wezterm start btop;; *) exec $t -e btop;; esac; done; exec gnome-system-monitor"]
        }
    }
}
