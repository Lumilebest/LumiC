import QtQuick
import qs.components as Components
import qs.services as Services
import qs.modules.panels
import qs.ui
// Module "Système" unique (remplace les 4 tuiles CPU / GPU / RAM / disque) :
//   - barre : CPU %, GPU % (si détecté) et RAM %, compacts, icônes neutres
//   - la tuile ne se colore (orange / rouge) que si l'une des 4 sources
//     passe en alerte (CPU chaud ou chargé, GPU, RAM, disque plein)
//   - clic : menu à onglets qui réutilise les panneaux existants ; s'il y
//     a une alerte, le menu s'ouvre directement sur l'onglet concerné
Components.Pill {
    id: root
    hue: Services.Theme.accent
    implicitWidth: row.implicitWidth + 16
    active: Services.PopupManager.isOpenFor(root)

    readonly property var stats: Services.SystemStats
    readonly property bool hasGpu: stats.gpuVendor.length > 0

    // --- niveaux d'alerte par source : 0 = ok, 1 = attention, 2 = danger ---
    Components.HystLevel { id: cpuLoadLv; value: root.stats.cpuLoad; warn: 0.80; danger: 0.95 }
    Components.HystLevel { id: cpuTempLv; value: root.stats.cpuTemp / 100; warn: 0.75; danger: 0.85 }
    // un GPU à 100 % en jeu est normal : seule sa température alerte
    Components.HystLevel { id: gpuTempLv; value: root.stats.gpuTemp / 100; warn: 0.78; danger: 0.86 }
    Components.HystLevel { id: ramLv; value: root.stats.ramLoad; warn: 0.80; danger: 0.92 }
    readonly property int cpuLevel: Math.max(cpuLoadLv.level, cpuTempLv.level)
    readonly property int gpuLevel: hasGpu ? gpuTempLv.level : 0
    readonly property int ramLevel: ramLv.level
    readonly property var currentDisk: {
        const disks = stats.disks;
        const sel = Services.Store.selectedDiskMount;
        return disks.find(d => d.mount === sel) || disks.find(d => d.mount === "/") || disks[0] || null;
    }
    readonly property real diskLoad: currentDisk && currentDisk.effGB > 0 ? currentDisk.usedGB / currentDisk.effGB : 0
    readonly property int diskLevel: diskLoad >= 0.9 ? 2 : diskLoad >= 0.75 ? 1 : 0
    readonly property int worst: Math.max(cpuLevel, gpuLevel, ramLevel, diskLevel)

    function levelColor(l) { return l >= 2 ? Services.Theme.danger : l >= 1 ? Services.Theme.warning : root.iconColor; }
    tint: worst >= 2 ? Services.Theme.danger : worst >= 1 ? Services.Theme.warning : root.hue

    // --- onglet du menu ---
    property string tab: "cpu"
    function alertTab() {
        const order = [["cpu", cpuLevel], ["gpu", gpuLevel], ["ram", ramLevel], ["disk", diskLevel]];
        let best = null;
        for (const [t, l] of order) if (l > 0 && (!best || l > best[1])) best = [t, l];
        return best ? best[0] : null;
    }
    onClicked: {
        if (!Services.PopupManager.isOpenFor(root)) {
            const t = alertTab();
            if (t) root.tab = t;
            if (root.tab === "gpu" && !root.hasGpu) root.tab = "cpu";
        }
        Services.PopupManager.toggleFor(root, systemPanelComponent, Services.Theme.menuM);
    }

    // Les panneaux déclenchent des relevés plus fins (top processus,
    // fréquences, RAPL…) seulement quand leur onglet est visible.
    readonly property bool open: Services.PopupManager.isOpenFor(root)
    Binding { target: Services.SystemStats; property: "cpuPopupOpen"; value: root.open && root.tab === "cpu" }
    Binding { target: Services.SystemStats; property: "gpuPopupOpen"; value: root.open && root.tab === "gpu" }
    Binding { target: Services.SystemStats; property: "ramPopupOpen"; value: root.open && root.tab === "ram" }
    Binding { target: Services.SystemStats; property: "cpuTipOpen"; value: Services.PopupManager.tipAnchor === root }

    function fmtGB(gb) { return gb >= 1000 ? (gb / 1024).toFixed(1) + " To" : gb.toFixed(1) + " Go"; }
    tip: ({
        title: "Système",
        rows: [
            ["Processeur", Math.round(stats.cpuLoad * 100) + " %" + (stats.cpuTemp > 0 ? "  · " + Math.round(stats.cpuTemp) + " °C" : "")]
        ].concat(hasGpu ? [["Carte graphique", Math.round(stats.gpuLoad * 100) + " %" + (stats.gpuTemp > 0 ? "  · " + Math.round(stats.gpuTemp) + " °C" : "")]] : [])
         .concat([["Mémoire", fmtGB(stats.ramUsedGB) + " / " + fmtGB(stats.ramTotalGB) + "  (" + Math.round(stats.ramLoad * 100) + " %)"]])
         .concat(currentDisk ? [["Disque " + currentDisk.mount, fmtGB(currentDisk.usedGB) + " / " + fmtGB(currentDisk.effGB) + "  (" + Math.round(diskLoad * 100) + " %)"]] : [])
    })

    Component {
        id: systemPanelComponent
        Column {
            spacing: 12

            Components.ChipRow {
                width: parent.width
                current: root.tab
                model: [{ id: "cpu", icon: "󰻠", label: "Processeur" }]
                    .concat(root.hasGpu ? [{ id: "gpu", icon: "󰢮", label: "GPU" }] : [])
                    .concat([{ id: "ram", icon: "", label: "Mémoire" }, { id: "disk", icon: "󰋊", label: "Disque" }])
                onPicked: (id) => root.tab = id
            }

            Loader {
                width: parent.width
                sourceComponent: root.tab === "gpu" ? gpuC : root.tab === "ram" ? ramC : root.tab === "disk" ? diskC : cpuC
                onLoaded: if (item) item.width = Qt.binding(() => width)
            }

            readonly property Component cpuC: Services.Parts.panel("CpuPanel")
            readonly property Component gpuC: Services.Parts.panel("GpuPanel")
            readonly property Component ramC: Services.Parts.panel("RamPanel")
            readonly property Component diskC: Services.Parts.panel("StoragePanel")
        }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 10

        Components.BarMeter { icon: "󰻠"; value: root.stats.cpuLoad; level: root.cpuLevel; tint: root.levelColor(level) }
        Components.BarMeter { visible: root.hasGpu; icon: "󰢮"; value: root.stats.gpuLoad; level: root.gpuLevel; tint: root.levelColor(level) }
        Components.BarMeter { icon: ""; value: root.stats.ramLoad; level: root.ramLevel; tint: root.levelColor(level) }
        // alerte disque : n'apparaît qu'en cas de besoin
        Text {
            visible: root.diskLevel > 0
            text: "󰋊"; font.pixelSize: 14
            color: root.levelColor(root.diskLevel)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

}
