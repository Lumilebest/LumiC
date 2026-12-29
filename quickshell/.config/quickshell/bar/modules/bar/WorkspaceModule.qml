import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.components as Components
import qs.services as Services
import qs.ui
// Identité + bureaux, façon shells Quickshell modernes :
//   - indicateur de bureaux : un point par bureau vide, les icônes des
//     applis (3 max) pour un bureau occupé ; le bureau actif est marqué
//     par une pilule « liquide ». Clic = aller au bureau, molette = défiler.
// Les données viennent directement de l'IPC Hyprland de Quickshell
// (plus de socket manuel ni d'appel hyprctl au démarrage).
Row {
    id: root
    spacing: 6
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    // focusedWorkspace est indéfini au démarrage jusqu'au premier changement
    // de bureau : repli sur le bureau du moniteur actif
    readonly property int focusedId: (Hyprland.focusedWorkspace ?? Hyprland.focusedMonitor?.activeWorkspace)?.id ?? 1
    // bureau affiché sur l'écran de la barre (≠ focusedId quand on travaille
    // sur un autre écran)
    readonly property var monitor: QsWindow.window?.screen ? Hyprland.monitorFor(QsWindow.window.screen) : null
    readonly property int activeId: monitor?.activeWorkspace?.id > 0 ? monitor.activeWorkspace.id : focusedId
    // nombre de points affichés : au moins 5, jusqu'au plus haut bureau
    // ouvert (bureaux spéciaux, id <= 0, ignorés), borné à 10
    readonly property var wsList: Hyprland.workspaces.values.filter(w => w.id > 0)
    readonly property int count: Math.min(10, Math.max(5, activeId, focusedId, ...wsList.map(w => w.id)))

    function wsFor(id) { return wsList.find(w => w.id === id) ?? null; }
    function goTo(id) {
        const ws = wsFor(id);
        if (ws) ws.activate();
        else Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })"); // config Hyprland en Lua
    }

    // --- icônes d'applis par bureau (idée Caelestia showWindows / Waybar
    // window-rewrite) : une icône par appli distincte, 3 au plus ---
    function appsFor(id) {
        const ws = wsFor(id);
        if (!ws) return [];
        const seen = [];
        for (const t of ws.toplevels.values) {
            const a = (t.wayland?.appId || t.lastIpcObject?.class || "").toString();
            if (a && !seen.includes(a)) seen.push(a);
            if (seen.length === 3) break;
        }
        return seen;
    }
    function iconFor(appId) {
        const e = DesktopEntries.heuristicLookup(appId);
        return e ? Quickshell.iconPath(e.icon, true) : "";
    }
    // largeur d'une case : point (8), pilule active vide (22) ou icônes
    function slotW(id) {
        const n = appsFor(id).length;
        return n === 0 ? (id === activeId ? 22 : 8) : n * 16 + (n - 1) * 3 + 12;
    }

    // --- bureau spécial (scratchpad « magic ») ouvert sur l'écran actif ---
    // Événement Hyprland "activespecial" : "special:nom,ECRAN" (nom vide = fermé).
    property var specials: ({})
    readonly property string specialName: specials[(monitor ?? Hyprland.focusedMonitor)?.name ?? ""] ?? ""
    function setSpecial(mon, name) {
        const m = Object.assign({}, specials);
        m[mon] = name.replace(/^special:/, "");
        specials = m;
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name !== "activespecial") return;
            const i = ev.data.lastIndexOf(",");
            root.setSpecial(ev.data.slice(i + 1), ev.data.slice(0, i));
        }
    }
    Component.onCompleted: {
        Hyprland.refreshMonitors();
    }
    // État initial, à l'arrivée de la réponse de refreshMonitors() (asynchrone) ;
    // ensuite l'événement ci-dessus fait foi.
    function initSpecial() {
        const name = monitor?.lastIpcObject?.specialWorkspace?.name;
        if (name !== undefined && specials[monitor.name] === undefined) setSpecial(monitor.name, name);
    }
    onMonitorChanged: initSpecial()
    Connections {
        target: root.monitor
        function onLastIpcObjectChanged() { root.initSpecial(); }
    }
    function toggleSpecial() {
        Hyprland.dispatch("hl.dsp.workspace.toggle_special(\"" + (specialName || "magic").replace(/[\\"]/g, "\\$&") + "\")");
    }

    // --- bureaux ---
    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        height: 30
        width: dots.implicitWidth + 16
        radius: Services.Theme.radiusS
        color: Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, 0.04)
        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        // Molette : on cumule angleDelta jusqu'à un cran (120) avant de
        // changer de bureau ; un pavé tactile ne saute plus 5 bureaux
        // d'un coup. Bureau spécial ouvert : la molette le referme.
        property real wheelAcc: 0
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (e) => {
                track.wheelAcc += e.angleDelta.y;
                if (Math.abs(track.wheelAcc) < 120) return;
                const dir = track.wheelAcc < 0 ? 1 : -1;
                track.wheelAcc = 0;
                if (root.specialName) { root.toggleSpecial(); return; }
                const next = root.focusedId + dir;
                if (next >= 1 && next <= 10) root.goTo(next);
            }
        }

        // Bureau actif : une goutte. La tête part vite vers la case visée, la
        // queue suit plus lentement ; soudées tant qu'elles sont proches,
        // elles se séparent sur un long trajet puis se rejoignent.
        // Géométrie tirée des largeurs cibles des cases (slotW) : pas besoin
        // d'attendre la mise en page animée.
        Components.Goo {
            id: blob
            readonly property int idx: Math.max(0, Math.min(root.count - 1, root.activeId - 1))
            readonly property real targetLeft: {
                let x = 0;
                for (let j = 1; j <= idx; j++) x += root.slotW(j) + dots.spacing;
                return x;
            }
            readonly property real targetW: root.slotW(idx + 1)
            readonly property bool hasIcons: root.appsFor(idx + 1).length > 0
            property bool animate: false
            Component.onCompleted: Qt.callLater(() => blob.animate = true)

            property real head: targetLeft + targetW / 2
            property real tail: targetLeft + targetW / 2
            property real halfW: targetW / 2 + (hasIcons ? 2 : 0)
            property real halfH: hasIcons ? 13 : 5
            Behavior on head  { enabled: blob.animate; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on tail  { enabled: blob.animate; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
            Behavior on halfW { enabled: blob.animate; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on halfH { enabled: blob.animate; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

            // au repos la queue est rentrée : contour parfaitement lisse
            readonly property real apart: Math.min(1, Math.abs(head - tail) / 16)

            anchors.fill: parent
            k: 18 * apart
            fill: Qt.rgba(Services.Theme.accent.r, Services.Theme.accent.g, Services.Theme.accent.b, hasIcons ? 0.7 : 1)
            glow: "white"
            gloss: 0
            radii: Qt.vector4d(13, 13, 0, 0)
            b0: Qt.vector4d(dots.x + head, height / 2, halfW, halfH)
            b1: Qt.vector4d(dots.x + tail, height / 2, Math.min(halfW, halfH) * 0.75 * apart, halfH * 0.75 * apart)
            visible: root.activeId <= root.count   // bureau au-delà du 10e : pas de case à marquer
            opacity: root.specialName ? 0.35 : 1
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }

        Row {
            id: dots
            anchors.centerIn: parent
            spacing: 5
            opacity: root.specialName ? 0.45 : 1
            Behavior on opacity { NumberAnimation { duration: 200 } }

            Repeater {
                model: root.count
                delegate: Item {
                    id: dot
                    required property int index
                    readonly property int wsId: index + 1
                    readonly property var ws: root.wsFor(wsId)
                    readonly property bool isActive: wsId === root.activeId
                    readonly property bool occupied: (ws?.toplevels?.values?.length ?? 0) > 0
                    readonly property bool urgent: ws?.urgent ?? false

                    readonly property var apps: root.appsFor(wsId)

                    width: root.slotW(wsId)
                    height: 22

                    // info-bulle : titres des fenêtres du bureau
                    readonly property var tip: ({
                        title: "Bureau " + wsId + (ws?.monitor && root.monitor && ws.monitor !== root.monitor ? " · " + ws.monitor.name : ""),
                        rows: (ws?.toplevels?.values ?? []).slice(0, 8).map(t => {
                            const app = (t.wayland?.appId || t.lastIpcObject?.class || "?").toString().replace(/^.*[.]/, "");
                            const title = t.title || "";
                            return [app, title.length > 60 ? title.slice(0, 59) + "…" : title];
                        })
                    })
                    Timer { id: tipDelay; interval: 450; onTriggered: if (dot.occupied) Services.PopupManager.showTip(dot) }

                    // bureau actif d'un autre écran, quand c'est lui qui a le focus
                    Rectangle {
                        visible: dot.wsId === root.focusedId && !dot.isActive
                        anchors.centerIn: parent
                        width: parent.width + 4; height: dot.apps.length > 0 ? 24 : 12; radius: Services.Theme.radiusS
                        color: "transparent"
                        border.width: 1; border.color: Services.Theme.accent
                    }
                    Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

                    // case vide : un point (le bureau actif est dessiné par la goutte)
                    Rectangle {
                        visible: dot.apps.length === 0
                        anchors.centerIn: parent
                        width: parent.width
                        height: 8
                        radius: 4
                        color: dot.urgent ? Services.Theme.danger
                            : dot.isActive ? "transparent"
                            : Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b,
                                      dotMa.containsMouse ? 0.70 : dot.occupied ? 0.55 : 0.18)
                        Behavior on color { ColorAnimation { duration: 180 } }
                    }

                    // case occupée : icônes des applis sur un fond discret
                    Rectangle {
                        visible: dot.apps.length > 0
                        anchors.fill: parent
                        radius: Services.Theme.radiusS
                        color: dot.urgent ? Qt.rgba(Services.Theme.danger.r, Services.Theme.danger.g, Services.Theme.danger.b, 0.35)
                            : dot.isActive ? "transparent"
                            : Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, dotMa.containsMouse ? 0.14 : 0.06)
                        Behavior on color { ColorAnimation { duration: 180 } }
                        Row {
                            anchors.centerIn: parent
                            spacing: 3
                            Repeater {
                                model: dot.apps
                                delegate: Item {
                                    required property string modelData
                                    width: 16; height: 16
                                    opacity: dot.isActive || dotMa.containsMouse ? 1 : 0.6
                                    Behavior on opacity { NumberAnimation { duration: 180 } }
                                    Image {
                                        id: appIcon
                                        anchors.fill: parent
                                        source: root.iconFor(parent.modelData)
                                        sourceSize: Qt.size(32, 32)
                                        asynchronous: true
                                        visible: status === Image.Ready
                                    }
                                    // pas d'icône dans le thème : initiale de l'appli
                                    Text {
                                        anchors.centerIn: parent
                                        visible: !appIcon.visible
                                        text: parent.modelData.replace(/^.*[.]/, "").charAt(0).toUpperCase()
                                        color: Services.Theme.text
                                        font.pixelSize: 11; font.weight: Font.Bold
                                    }
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: dotMa
                        anchors.fill: parent
                        anchors.margins: -2
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: { Services.Sounds.hover(); tipDelay.restart(); }
                        onExited: { tipDelay.stop(); Services.PopupManager.hideTip(dot); }
                        onClicked: { tipDelay.stop(); Services.PopupManager.hideTip(dot); Services.Sounds.click(); root.goTo(dot.wsId); }
                    }
                }
            }
        }
    }

    // puce du bureau spécial : n'apparaît que s'il est ouvert, clic = le refermer
    Components.Pill {
        anchors.verticalCenter: parent.verticalCenter
        visible: implicitWidth > 1
        implicitWidth: root.specialName ? specRow.implicitWidth + 18 : 0
        clip: true
        active: true
        onClicked: root.toggleSpecial()
        tip: root.specialName ? ({ title: "Bureau spécial", rows: [["Ouvert", root.specialName], ["Clic", "refermer"]] }) : null
        Row {
            id: specRow
            anchors.centerIn: parent
            spacing: 5
            Text { text: "󰐃"; color: Services.Theme.accent; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
            Text { text: root.specialName; color: Services.Theme.text; font.pixelSize: 12; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
