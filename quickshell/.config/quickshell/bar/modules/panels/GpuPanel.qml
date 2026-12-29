import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
Item {
    id: root
    implicitHeight: col.implicitHeight

    readonly property bool hasVram: Services.SystemStats.gpuVendor === "nvidia" || Services.SystemStats.gpuVendor === "amd"
    readonly property bool hasTemp: Services.SystemStats.gpuTemp > 0
    readonly property string vendorLabel: Services.SystemStats.gpuVendor === "nvidia" ? "Nvidia"
                                         : Services.SystemStats.gpuVendor === "amd" ? "AMD"
                                         : "Intel"
    readonly property real vramLoad: Services.SystemStats.vramTotalGB > 0 ? Services.SystemStats.vramUsedGB / Services.SystemStats.vramTotalGB : 0

    function loadColor(v) {
        return v >= 0.85 ? Services.Theme.danger : v >= 0.6 ? Services.Theme.warning : Services.Theme.popupAccent;
    }
    function vramColor(v) {
        return v >= 0.92 ? Services.Theme.danger : v >= 0.75 ? Services.Theme.warning : Services.Theme.popupAccent;
    }
    function tempColor(t) {
        return t >= 85 ? Services.Theme.danger : t >= 75 ? Services.Theme.warning : Services.Theme.popupAccent;
    }
    function pct(v) { return Math.round(v * 100) + "%"; }
    readonly property real peak: {
        let m = 0;
        for (const v of Services.SystemStats.gpuHistory) if (v > m) m = v;
        return m;
    }
    readonly property real maxProcMem: {
        let m = 0.01;
        for (const p of Services.SystemStats.gpuProcesses) if (p.memGB > m) m = p.memGB;
        return m;
    }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 10

        Components.PanelHeader {
            kicker: "Carte graphique"
            title: Services.SystemStats.gpuName.length > 0 ? Services.SystemStats.gpuName : root.vendorLabel
        }

        // --- Diagnostic : ce qui ne marche pas / n'est pas normal ---
        Components.HintBanner {
            visible: root.hasTemp && Services.SystemStats.gpuTemp >= 88
            critical: true
            title: "Le GPU est très chaud (" + Services.SystemStats.gpuTemp.toFixed(0) + "°C)"
            text: "Vérifie la ventilation du boîtier et la courbe des ventilateurs de la carte."
        }
        Components.HintBanner {
            visible: root.hasVram && root.vramLoad >= 0.95
            title: "Mémoire vidéo presque pleine"
            text: "Ferme les applications qui utilisent le GPU (liste plus bas) pour éviter les saccades."
        }
        Components.HintBanner {
            visible: Services.SystemStats.gpuVendor === "nvidia" && Services.SystemStats.nvidiaFailed
            critical: true
            title: "nvidia-smi ne répond pas"
            text: "Le pilote Nvidia n'est probablement pas chargé (mise à jour du noyau ou du pilote sans redémarrage ?). Redémarre, puis vérifie :"
            command: "nvidia-smi"
        }
        Components.HintBanner {
            visible: Services.SystemStats.gpuVendor === "intel" && !Services.SystemStats.hasIntelGpuTop
            title: "Détails du GPU Intel indisponibles"
            text: "L'outil intel_gpu_top est requis pour lire la charge :"
            command: "sudo pacman -S intel-gpu-tools"
        }
        Components.HintBanner {
            visible: Services.SystemStats.gpuVendor === "intel" && Services.SystemStats.hasIntelGpuTop && Services.SystemStats.intelFailed
            title: "intel_gpu_top n'a pas les droits nécessaires"
            text: "Donne-lui l'accès aux compteurs de performance (une seule fois) :"
            command: "sudo setcap cap_perfmon=ep $(which intel_gpu_top)"
        }
        Components.HintBanner {
            visible: Services.SystemStats.gpuVendor === "amd" && Services.SystemStats.warmedUp && Services.SystemStats.amdHwmonPath.length === 0
            title: "Capteurs du GPU AMD introuvables"
            text: "Le fichier gpu_busy_percent est absent : le pilote amdgpu est-il chargé ?"
            command: "lsmod | grep amdgpu"
        }

        // --- Charge en direct ---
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
                    value: Services.SystemStats.gpuLoad
                    color: root.loadColor(Services.SystemStats.gpuLoad)
                    text: Math.round(Services.SystemStats.gpuLoad * 100) + "%"
                    label: "Charge"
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
                        values: Services.SystemStats.gpuHistory
                        color: root.loadColor(Services.SystemStats.gpuLoad)
                    }

                    Row {
                        width: parent.width
                        spacing: 10

                        Column {
                            width: (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Fréquence"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: Services.SystemStats.gpuClockMHz > 0 ? Services.SystemStats.gpuClockMHz + " MHz" : "--"
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                elide: Text.ElideRight; width: parent.width
                            }
                        }
                        Column {
                            width: (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Conso."; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: Services.SystemStats.gpuPowerW > 0 ? Services.SystemStats.gpuPowerW.toFixed(0) + " W" : "--"
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                            }
                        }
                    }
                }
            }
        }

        // --- VRAM et température : deux cartes côte à côte ---
        Row {
            id: metrics
            width: parent.width
            spacing: 10
            visible: root.hasVram || root.hasTemp
            readonly property int count: (root.hasVram ? 1 : 0) + (root.hasTemp ? 1 : 0)
            readonly property real cardW: count > 0 ? (width - spacing * (count - 1)) / count : width
            readonly property real cardH: Math.max(vramCol.implicitHeight, tempCol.implicitHeight) + 28

            Components.GlassTile {
                visible: root.hasVram
                width: metrics.cardW
                height: metrics.cardH
                radius: Services.Theme.radius

                Column {
                    id: vramCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Row {
                        spacing: 8
                        Components.PanelIcon { size: 24; icon: "󰘚"; color: root.vramColor(root.vramLoad); anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Mémoire vidéo"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Utilisée"
                        value: Services.SystemStats.vramUsedGB.toFixed(1) + " Go"
                        valueColor: root.vramColor(root.vramLoad)
                        bar: root.vramLoad
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Totale"
                        value: Services.SystemStats.vramTotalGB.toFixed(1) + " Go"
                    }
                }
            }

            Components.GlassTile {
                visible: root.hasTemp
                width: metrics.cardW
                height: metrics.cardH
                radius: Services.Theme.radius

                Column {
                    id: tempCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Row {
                        spacing: 8
                        Components.PanelIcon { size: 24; icon: "󰔏"; color: root.tempColor(Services.SystemStats.gpuTemp); anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Température"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Actuelle"
                        value: Services.SystemStats.gpuTemp.toFixed(0) + "°C"
                        valueColor: root.tempColor(Services.SystemStats.gpuTemp)
                        bar: Services.SystemStats.gpuTemp / 100
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Consommation"
                        value: Services.SystemStats.gpuPowerW > 0 ? Services.SystemStats.gpuPowerW.toFixed(0) + " W" : "--"
                    }
                }
            }
        }

        // --- Processus utilisant le GPU (VRAM) ---
        Components.GlassCard {
            visible: Services.SystemStats.gpuProcesses.length > 0
            width: parent.width
            height: procColumn.implicitHeight + 28
            radius: Services.Theme.radius
            elevated: false
            borderOpacity: 0.14

            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Column {
                id: procColumn
                anchors.fill: parent
                anchors.margins: 14
                spacing: 4

                Item {
                    width: parent.width
                    height: 22
                    Text { text: "Processus utilisant le GPU"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold }
                    Text { anchors.right: parent.right; text: "VRAM"; color: Services.Theme.textDim; font.pixelSize: 11 }
                }

                Repeater {
                    // modèle = nombre de lignes : les délégués sont conservés et juste
                    // mis à jour quand la liste est rafraîchie (au lieu d'être tous
                    // détruits/recréés toutes les quelques secondes -> clignotement,
                    // survol perdu, animations de largeur jamais jouées).
                    model: (Services.SystemStats.gpuProcesses || []).length
                    delegate: Components.ProcRow {
                        required property int index
                        readonly property var modelData: { const l = Services.SystemStats.gpuProcesses || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                        width: procColumn.width
                        name: modelData.name
                        valueText: modelData.memGB.toFixed(2) + " Go"
                        accent: Services.Theme.popupAccent
                        fraction: modelData.memGB / root.maxProcMem
                    }
                }
            }
        }

        // --- Réglages : GPU surveillé (si plusieurs) + affichage dans la barre ---
        Column {
            width: parent.width
            spacing: 4
            visible: Services.SystemStats.gpuAvailable.length > 1
            Text { text: "GPU surveillé"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold; leftPadding: 4 }
            Components.ChipRow {
                width: parent.width
                model: Services.SystemStats.gpuAvailable.map(g => ({ id: g.vendor, label: (g.vendor === "nvidia" ? "Nvidia" : g.vendor === "amd" ? "AMD" : "Intel") + (g.name ? " · " + g.name.replace(/^(GeForce|Radeon)\s+/, "").slice(0, 16) : "") }))
                current: Services.SystemStats.gpuVendor
                onPicked: (id) => Services.Store.gpuSelected = id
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
