import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import qs.components as Components
import qs.services as Services
import qs.ui
Components.Pill {
    id: root
    hue: Services.Theme.periwinkle
    // icônes « passives » (l'appli signale qu'elle n'a rien à montrer) masquées
    readonly property var items: SystemTray.items.values.filter(i => i.status !== Status.Passive)
    visible: items.length > 0
    // Largeur cible calculée d'avance ; la Behavior de Pill l'anime, et la
    // zone des icônes suit la largeur réelle de la pilule (une seule
    // animation : les icônes ne dépassent jamais du fond).
    implicitWidth: 12 + toggle.width + (collapsed ? 0 : 4 + row.implicitWidth)
    color: "transparent"
    clip: true

    // Repli : les icônes se rangent derrière un chevron (état mémorisé).
    readonly property bool attention: items.some(i => i.status === Status.NeedsAttention)
    readonly property bool collapsed: Services.Store.trayCollapsed

    Row {
        id: outer
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: 6
        spacing: 4

        // chevron replier / déplier
        Item {
            id: toggle
            width: 18; height: 22
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                anchors.fill: parent
                anchors.margins: -2
                radius: Services.Theme.radiusS
                color: toggleMa.containsMouse ? Services.Theme.bgAlt : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            Text {
                anchors.centerIn: parent
                text: "󰅂"   // chevron droit ; pivoté quand déplié
                rotation: root.collapsed ? 0 : 180
                Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                color: Services.Theme.text
                font.pixelSize: 14
            }
            // une appli repliée demande l'attention
            Rectangle {
                visible: root.collapsed && root.attention
                anchors.right: parent.right; anchors.top: parent.top
                width: 6; height: 6; radius: 3
                color: Services.Theme.warning
            }
            MouseArea {
                id: toggleMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { Services.Sounds.click(); Services.Store.trayCollapsed = !Services.Store.trayCollapsed; }
            }
        }

        // icônes : largeur animée vers 0 quand replié
        Item {
            id: iconsClip
            anchors.verticalCenter: parent.verticalCenter
            height: 22
            clip: true
            width: Math.max(0, Math.min(row.implicitWidth, root.width - 12 - toggle.width - 4))
            visible: width > 0

            Row {
                id: row
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    // modèle natif, pas le tableau filtré : il serait recréé en entier au
                    // moindre changement d'état d'une icône (menu ouvert refermé)
                    model: SystemTray.items
                    delegate: Item {
                        id: trayIcon
                        width: 22; height: 22
                        visible: modelData.status !== Status.Passive
                        // Apparition en cascade : au dépliage (ou à l'arrivée
                        // d'une nouvelle icône), chaque icône se
                        // fond l'une après l'autre ; au repli, elles s'effacent
                        // aussitôt pendant que la pilule se referme.
                        property bool popped: false
                        opacity: popped ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Timer {
                            id: popDelay
                            interval: 40 + trayIcon.index * 45
                            onTriggered: trayIcon.popped = !root.collapsed
                        }
                        Component.onCompleted: if (!root.collapsed) popDelay.start()
                        Connections {
                            target: root
                            function onCollapsedChanged() {
                                if (root.collapsed) { popDelay.stop(); trayIcon.popped = false; }
                                else popDelay.restart();
                            }
                        }

                        required property var modelData
                        required property int index
                        readonly property var tip: ({
                            title: modelData.tooltipTitle || modelData.title || modelData.id,
                            rows: modelData.tooltipDescription ? [["", modelData.tooltipDescription.replace(/<[^>]*>/g, "").slice(0, 80)]] : []
                        })
                        Timer { id: tipDelay; interval: 450; onTriggered: Services.PopupManager.showTip(trayIcon) }

                        // La Pill parente n'a pas de fond (color: "transparent") pour
                        // ne pas mettre toute la zone tray en évidence au survol ;
                        // on donne donc un retour visuel par icône à la place.
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -3
                            radius: Services.Theme.radiusS
                            color: trayMa.containsMouse ? Services.Theme.bgAlt : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }

                        IconImage {
                            anchors.fill: parent
                            anchors.margins: 2
                            source: trayIcon.modelData.icon
                            implicitSize: 18
                            asynchronous: true
                        }

                        QsMenuAnchor {
                            id: menuAnchor
                            menu: trayIcon.modelData.menu
                            anchor.item: trayIcon
                            anchor.rect.y: trayIcon.height
                            anchor.adjustment: PopupAdjustment.Slide | PopupAdjustment.Resize
                        }

                        MouseArea {
                            id: trayMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onContainsMouseChanged: {
                                if (containsMouse) tipDelay.restart();
                                else { tipDelay.stop(); Services.PopupManager.hideTip(trayIcon); }
                            }
                            onWheel: (w) => trayIcon.modelData.scroll(w.angleDelta.y || w.angleDelta.x, w.angleDelta.y === 0)
                            onClicked: (mouse) => {
                                tipDelay.stop();
                                Services.PopupManager.hideTip(trayIcon);
                                if (mouse.button === Qt.MiddleButton) {
                                    trayIcon.modelData.secondaryActivate();
                                } else if (mouse.button === Qt.LeftButton) {
                                    if (trayIcon.modelData.onlyMenu) {
                                        if (trayIcon.modelData.hasMenu) menuAnchor.open();
                                    } else {
                                        trayIcon.modelData.activate();
                                    }
                                } else if (trayIcon.modelData.hasMenu) {
                                    menuAnchor.open();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
