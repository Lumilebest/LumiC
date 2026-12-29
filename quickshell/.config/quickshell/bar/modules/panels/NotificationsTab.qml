import QtQuick
import Quickshell
import qs.services as Services
import qs.components as Components
import qs.ui
Item {
    id: root
    implicitWidth: 464
    implicitHeight: 510

    SystemClock { id: clock; precision: SystemClock.Minutes }
    function ago(ts) {
        if (!ts) return "";
        const min = Math.floor((clock.date.getTime() - ts) / 60000);
        if (min < 1) return "à l'instant";
        if (min < 60) return min + " min";
        if (min < 1440) return Math.floor(min / 60) + " h";
        return min < 2880 ? "hier" : Math.floor(min / 1440) + " j";
    }

    Column {
        id: outerCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        // --- Bandeau Ne pas déranger ---
        Components.GlassCard {
            width: parent.width
            height: 48
            radius: Services.Theme.radius
            elevated: false
            borderOpacity: 0.14

            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Row {
                anchors.fill: parent
                anchors.leftMargin: 10; anchors.rightMargin: 12
                spacing: 10

                Components.PanelIcon {
                    size: 32
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰂛"
                    color: Services.NotificationsX.dndEnabled ? Services.Theme.popupAccent : Services.Theme.textDim
                }

                Column {
                    id: dndCol
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text { text: "Ne pas déranger"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold }
                    Text {
                        text: !Services.NotificationsX.dndEnabled
                            ? (Services.NotificationsX.autoQuiet ? "Auto : " + Services.NotificationsX.autoQuietReason : "Désactivé")
                            : Services.NotificationsX.dndUntil > 0 ? "Jusqu'à " + Qt.formatTime(new Date(Services.NotificationsX.dndUntil), "hh:mm")
                            : "Actif indéfiniment"
                        color: Services.Theme.textDim
                        font.pixelSize: 11
                    }
                }

                // espace flexible : les boutons se calent à droite sans déborder
                Item {
                    height: 1
                    width: Math.max(0, parent.width - 32 - dndCol.implicitWidth
                                   - (dndPresets.visible ? dndPresets.implicitWidth : dndStop.width) - parent.spacing * 3)
                }

                Row {
                    id: dndPresets
                    visible: !Services.NotificationsX.dndEnabled
                    spacing: 4
                    anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: [{l:"30m", v:30}, {l:"1h", v:60}, {l:"∞", v:0}]
                        delegate: Rectangle {
                            width: 34; height: 24; radius: Services.Theme.radiusS
                            color: dndPresetArea.containsMouse ? Services.Theme.surface : Services.Theme.bgAlt
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text { anchors.centerIn: parent; text: modelData.l; font.pixelSize: 11; font.weight: Font.Bold; color: Services.Theme.text }
                            MouseArea {
                                id: dndPresetArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.NotificationsX.setDnd(true, modelData.v)
                            }
                        }
                    }
                }

                Rectangle {
                    id: dndStop
                    visible: Services.NotificationsX.dndEnabled
                    width: 60; height: 24; radius: Services.Theme.radiusS
                    anchors.verticalCenter: parent.verticalCenter
                    color: Services.Theme.bgAlt
                    Text { anchors.centerIn: parent; text: "Arrêter"; font.pixelSize: 11; font.weight: Font.Bold; color: Services.Theme.text }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Services.NotificationsX.setDnd(false, 0) }
                }
            }
        }

        Item {
            id: headRow
            width: parent.width
            height: clearNotifLabel.implicitHeight
            Text { text: Services.NotificationsX.history.length + (Services.NotificationsX.history.length > 1 ? " notifications" : " notification"); color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold }
            Text {
                id: clearNotifLabel
                anchors.right: parent.right
                // irréversible : même garde-fou (confirmation 3s) que
                // "Tout effacer" sur le presse-papiers, ailleurs dans le shell
                property bool armed: false
                text: armed ? "Confirmer ?" : "Tout effacer"
                font.weight: (armed) ? Font.Bold : Font.Medium
                color: armed ? Services.Theme.danger : Services.Theme.popupAccent
                font.pixelSize: 12
                Behavior on color { ColorAnimation { duration: 120 } }
                Timer { id: clearNotifDisarm; interval: 3000; onTriggered: clearNotifLabel.armed = false }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (clearNotifLabel.armed) {
                            Services.NotificationsX.clearAll();
                            clearNotifLabel.armed = false;
                            clearNotifDisarm.stop();
                        } else {
                            clearNotifLabel.armed = true;
                            clearNotifDisarm.restart();
                        }
                    }
                }
            }
        }

        Flickable {
            width: parent.width
            // place réelle dans l'onglet (48 = bandeau Ne pas déranger)
            height: Math.max(0, root.height - 48 - headRow.height - outerCol.spacing * 2)
            contentHeight: listCol.implicitHeight
            clip: true

            Column {
                id: listCol
                width: parent.width
                spacing: 6

                Column {
                    visible: Services.NotificationsX.history.length === 0
                    width: parent.width
                    topPadding: 40
                    spacing: 8
                    Text { text: "󰂚"; font.pixelSize: 28; color: Services.Theme.textDim; anchors.horizontalCenter: parent.horizontalCenter }
                    Text { text: "Aucune notification"; color: Services.Theme.textDim; font.pixelSize: 13; anchors.horizontalCenter: parent.horizontalCenter }
                }

                Repeater {
                    model: Services.NotificationsX.history
                    delegate: Components.GlassCard {
                        width: listCol.width
                        id: card
                        readonly property string body: (modelData.body ?? "").replace(/\s*\n\s*/g, " ").replace(/\*\*|`/g, "")
                        readonly property string app: modelData.appName ?? ""
                        height: body || modelData.code ? 58 : 46
                        radius: 14
                        elevated: false

                        opacity: 0
                        Component.onCompleted: opacity = 1   // fondu d'apparition (le Timer visait un `parent` inexistant)
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        HoverHandler { id: cardHover }

                        // application : son icône, sinon son initiale
                        Components.IconBadge {
                            id: badge
                            x: 10
                            anchors.verticalCenter: parent.verticalCenter
                            size: 30
                            app: card.app
                            icon: card.app ? "" : "󰂚"
                        }

                        Column {
                            anchors.left: badge.right; anchors.leftMargin: 10
                            anchors.right: parent.right; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Item {
                                width: parent.width
                                height: title.implicitHeight
                                Text {
                                    id: title
                                    width: parent.width - 66
                                    text: (modelData.summary ?? "").replace(/\s*\n\s*/g, " ").replace(/\*\*|`/g, "") + ((modelData.count ?? 1) > 1 ? "  ×" + modelData.count : "")
                                    color: Services.Theme.text
                                    font.pixelSize: 13; font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                // l'âge laisse place à la croix au survol
                                Text {
                                    visible: !cardHover.hovered
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.ago(modelData.timestamp)
                                    color: Services.Theme.textDim
                                    font.pixelSize: 11
                                }
                            }
                            Text {
                                visible: text.length > 0
                                width: parent.width - (histCode.visible ? histCode.width + 8 : 0)
                                text: card.body
                                color: Services.Theme.textDim
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            visible: cardHover.hovered
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.rightMargin: 12; anchors.topMargin: 11
                            text: "✕"
                            color: dismissArea.containsMouse ? Services.Theme.danger : Services.Theme.text
                            font.pixelSize: 12
                            Behavior on color { ColorAnimation { duration: 120 } }
                            MouseArea {
                                id: dismissArea
                                anchors.fill: parent
                                anchors.margins: -8
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Services.NotificationsX.dismiss(modelData)
                            }
                        }

                        // code 2FA : copie en un clic
                        Rectangle {
                            id: histCode
                            visible: !!modelData.code
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 8
                            height: 20; radius: Services.Theme.radiusS
                            width: histCodeTxt.implicitWidth + 14
                            property bool copied: false
                            color: Qt.rgba(Services.Theme.accent.r, Services.Theme.accent.g, Services.Theme.accent.b, histCodeMa.containsMouse ? 0.32 : 0.18)
                            Text {
                                id: histCodeTxt
                                anchors.centerIn: parent
                                text: histCode.copied ? "󰄬  Copié" : "󰆏 " + (modelData.code ?? "")
                                color: Services.Theme.text; font.pixelSize: 11; font.weight: Font.Bold
                            }
                            MouseArea {
                                id: histCodeMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { Services.NotificationsX.copyCode(modelData); histCode.copied = true; }
                            }
                        }
                    }
                }
            }
        }
    }
}
