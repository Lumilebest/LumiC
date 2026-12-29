import QtQuick
import Quickshell.Io
import Quickshell.Widgets
import qs.components as Components
import qs.services as Services
import qs.ui
Item {
    id: root
    implicitHeight: col.implicitHeight

    readonly property var currentDisk: {
        const disks = Services.SystemStats.disks;
        const sel = Services.Store.selectedDiskMount;
        return disks.find(d => d.mount === sel) || disks.find(d => d.mount === "/") || disks[0] || null;
    }
    readonly property real diskLoad: currentDisk && currentDisk.effGB > 0 ? currentDisk.usedGB / currentDisk.effGB : 0

    function loadColor(l) { return l >= 0.9 ? Services.Theme.danger : l >= 0.75 ? Services.Theme.warning : Services.Theme.popupAccent; }
    function fmt(gb) { return gb >= 1024 ? (gb / 1024).toFixed(2) + " To" : gb.toFixed(1) + " Go"; }
    function baseName(m) { return m === "/" ? "Système" : m.split("/").filter(x => x.length).pop() || m; }
    function pct(v) { return Math.round(v * 100) + "%"; }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 10

        Components.PanelHeader {
            kicker: "Stockage"
            title: root.currentDisk ? root.baseName(root.currentDisk.mount) : "Aucun disque"
        }

        // --- Diagnostic : ce qui ne marche pas / n'est pas normal ---
        Components.HintBanner {
            visible: root.currentDisk !== null && root.diskLoad >= 0.95
            critical: true
            title: "Disque presque plein (" + root.pct(root.diskLoad) + ")"
            text: Services.Distro.ostree ? "Libère de la place : applications Flatpak inutilisées, anciennes images du système et journaux systemd :"
                                         : "Libère de la place : vide le cache de pacman (paccache vient de pacman-contrib) et réduis les journaux systemd :"
            command: Services.Distro.ostree ? "flatpak uninstall --unused; rpm-ostree cleanup -bm; sudo journalctl --vacuum-size=200M"
                                            : "sudo paccache -rk1 && sudo journalctl --vacuum-size=200M"
        }
        Components.HintBanner {
            visible: root.currentDisk !== null && root.diskLoad >= 0.9 && root.diskLoad < 0.95
            title: "Disque bientôt plein (" + root.pct(root.diskLoad) + ")"
            text: "Pense à faire du ménage avant qu'il ne soit saturé (" + (Services.Distro.ostree ? "Flatpak inutilisés" : "cache pacman") + ", journaux, anciens fichiers)."
        }
        Components.HintBanner {
            visible: root.currentDisk === null && (Services.SystemStats.lacks("df") || Services.SystemStats.warmedUp)
            critical: true
            title: "Aucun disque détecté"
            text: Services.SystemStats.lacks("df") ? "La commande df est introuvable :" : "df n'a renvoyé aucun disque. Vérifie à la main :"
            command: Services.SystemStats.lacks("df") ? "sudo pacman -S coreutils" : "df -h"
        }
        Components.HintBanner {
            visible: Services.SystemStats.lacks("xdg-open")
            title: "Impossible d'ouvrir le gestionnaire de fichiers"
            text: "La commande xdg-open est introuvable :"
            command: "sudo pacman -S xdg-utils"
        }

        // --- Occupation : anneau + détail ---
        Components.GlassTile {
            visible: root.currentDisk !== null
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
                    value: root.diskLoad
                    color: root.loadColor(root.diskLoad)
                    text: Math.round(root.diskLoad * 100) + "%"
                    label: "Occupé"
                }

                Column {
                    width: parent.width - ring.width - 16
                    height: parent.height
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 14
                        Text {
                            text: root.currentDisk ? root.fmt(root.currentDisk.usedGB) + " occupés" : "--"
                            color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold
                        }
                        Text {
                            anchors.right: parent.right
                            text: root.currentDisk ? "sur " + root.fmt(root.currentDisk.effGB) : "--"
                            color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold
                        }
                    }

                    // barre d'occupation segmentée
                    Rectangle {
                        width: parent.width
                        height: 14
                        radius: Services.Theme.radiusS
                        color: Qt.rgba(1, 1, 1, 0.08)
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, root.diskLoad))
                            height: parent.height
                            radius: Services.Theme.radiusS
                            color: root.loadColor(root.diskLoad)
                            Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 200 } }
                        }
                    }

                    Text {
                        text: root.currentDisk ? root.fmt(root.currentDisk.availGB) + " libres" : "--"
                        color: Services.Theme.text; font.pixelSize: 14; font.weight: Font.Bold
                        elide: Text.ElideRight; width: parent.width
                    }

                    Row {
                        width: parent.width
                        spacing: 10

                        Column {
                            width: (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Format"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: root.currentDisk ? root.currentDisk.fsType : "--"
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                elide: Text.ElideRight; width: parent.width
                            }
                        }
                        Column {
                            width: (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Montage"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: root.currentDisk ? root.currentDisk.mount : "--"
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                elide: Text.ElideMiddle; width: parent.width
                            }
                        }
                    }
                }
            }
        }

        // --- Tous les disques : occupation, clic = le détailler ci-dessus ---
        Components.GlassTile {
            visible: Services.SystemStats.disks.length > 1
            width: parent.width
            height: visible ? disksCol.implicitHeight + 28 : 0

            Column {
                id: disksCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.margins: 14
                spacing: 6
                Text { text: "Disques"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold; bottomPadding: 2 }
                Repeater {
                    // modèle = nombre de lignes : les délégués sont gardés d'un relevé à l'autre
                    model: (Services.SystemStats.disks || []).length
                    delegate: Rectangle {
                        id: diskRow
                        required property int index
                        readonly property var disk: { const l = Services.SystemStats.disks || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                        readonly property bool sel: root.currentDisk && root.currentDisk.mount === disk.mount
                        readonly property real load: disk.effGB > 0 ? disk.usedGB / disk.effGB : 0
                        width: disksCol.width; height: 44
                        radius: Services.Theme.radiusS
                        color: diskArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
                        border.width: sel ? 1.5 : 0
                        border.color: Services.Theme.popupAccent
                        Behavior on color { ColorAnimation { duration: 120 } }

                        // remplissage = occupation
                        ClippingRectangle {
                            anchors.fill: parent
                            radius: diskRow.radius
                            color: "transparent"
                            Rectangle {
                                width: parent.width * Math.min(1, diskRow.load)
                                height: parent.height
                                readonly property color tone: root.loadColor(diskRow.load)
                                color: Qt.rgba(tone.r, tone.g, tone.b, 0.16)
                            }
                        }
                        Components.IconBadge {
                            id: diskBadge
                            anchors.left: parent.left; anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            size: 28; icon: "󰋊"; on: diskRow.sel
                        }
                        Column {
                            anchors.left: diskBadge.right; anchors.leftMargin: 10
                            anchors.right: diskPct.left; anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            Text { width: parent.width; elide: Text.ElideRight; text: root.baseName(diskRow.disk.mount ?? "/"); color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold }
                            Text { width: parent.width; elide: Text.ElideRight; text: root.fmt(diskRow.disk.availGB ?? 0) + " libres"; color: Services.Theme.textDim; font.pixelSize: 11 }
                        }
                        Text {
                            id: diskPct
                            anchors.right: parent.right; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.pct(diskRow.load)
                            color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                        }
                        MouseArea {
                            id: diskArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.Store.selectedDiskMount = diskRow.disk.mount
                        }
                    }
                }
            }
        }

        Components.ActionTile {
            width: parent.width
            icon: "󰉋"
            label: "Ouvrir dans les fichiers"
            onTriggered: openProc.startDetached()
        }
        Process {
            id: openProc
            command: ["xdg-open", root.currentDisk ? root.currentDisk.mount : "/"]
        }
    }
}
