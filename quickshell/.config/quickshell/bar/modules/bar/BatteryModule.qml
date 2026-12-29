import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
Components.Pill {
    id: root
    hue: Services.Theme.mint
    implicitWidth: row.implicitWidth + 20
    active: Services.PopupManager.isOpenFor(root)

    // batterie faible : tuile orange puis rouge qui bat doucement
    readonly property bool low: Services.BatteryX.hasBattery && !Services.BatteryX.plugged && Services.BatteryX.percentage <= 20
    tint: low ? Services.Theme.danger : (Services.BatteryX.hasBattery && !Services.BatteryX.plugged && Services.BatteryX.percentage <= 40) ? Services.Theme.warning : root.hue

    onClicked: Services.PopupManager.toggleFor(root, batteryPanelComponent, Services.Theme.menuM)

    readonly property var batt: Services.BatteryX
    tip: ({
        title: batt.hasBattery ? "Batterie" : "Profil énergétique",
        rows: (batt.hasBattery ? [
            ["Charge", Math.round(batt.percentage) + " %" + "  · " + batt.stateLabel],
            [batt.charging ? "Pleine dans" : "Autonomie", root.remaining()],
            ["Santé", batt.health > 0 ? Math.round(batt.health) + " %" : "—"]
        ] : []).concat([["Profil", root.profileLabel(batt.activeProfile)], ["Super + P", "changer de profil"]])
    })

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            text: Services.BatteryX.hasBattery
                  ? Services.BatteryX.icon
                  : (Services.BatteryX.activeProfile === "performance" ? "󰓅" : Services.BatteryX.activeProfile === "power-saver" ? "󰾆" : "󰗑")
            anchors.verticalCenter: parent.verticalCenter
            font.pixelSize: 14
            color: !Services.BatteryX.hasBattery ? root.iconColor
                 : Services.BatteryX.plugged ? Services.Theme.success
                 : Services.BatteryX.percentage <= 20 ? Services.Theme.danger
                 : Services.BatteryX.percentage <= 40 ? Services.Theme.warning
                 : root.iconColor
            Behavior on color { ColorAnimation { duration: 180 } }
        }
        // sans batterie (fixe) : l'icône du profil suffit, libellé dans l'info-bulle
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: Services.BatteryX.hasBattery
            text: Math.round(Services.BatteryX.percentage) + "%"
            color: root.low
                   ? Services.Theme.danger : Services.Theme.text
            font.pixelSize: 13; font.weight: Font.Bold
            Behavior on color { ColorAnimation { duration: 180 } }
        }
    }

    function profileIcon(p) {
        return p === "performance" ? "󰓅" : p === "power-saver" ? "󰾆" : "󰗑";
    }
    function profileColor(p) {
        return root.iconColor;
    }

    function profileLabel(p) {
        return p === "performance" ? "Performance" : p === "power-saver" ? "Économie" : "Équilibré";
    }

    // UPower renvoie 0 tant que la durée est inconnue
    function remaining() {
        const t = batt.charging ? batt.timeToFull : batt.timeToEmpty;
        return t > 0 ? formatDuration(t) : batt.full ? "pleine" : batt.plugged && !batt.charging ? "sur secteur" : "calcul…";
    }

    // formate des secondes en "Xh YYmin" au-delà d'une heure, sinon "X min"
    function formatDuration(seconds) {
        const totalMin = Math.round(seconds / 60);
        if (totalMin < 60) return totalMin + " min";
        const h = Math.floor(totalMin / 60);
        const m = totalMin % 60;
        return m > 0 ? h + "h " + String(m).padStart(2, "0") + "min" : h + "h";
    }

    Component {
        id: batteryPanelComponent
        Column {
        width: 292
        spacing: 12

        Components.PanelHeader {
            kicker: "Énergie"
            title: root.profileLabel(Services.BatteryX.activeProfile)
            sub: "Profil actif · Super + P pour en changer"
        }

        Components.HintBanner {
            visible: Services.BatteryX.hasBattery && Services.BatteryX.percentage <= 10 && !Services.BatteryX.plugged
            critical: true
            title: "Batterie très faible (" + Math.round(Services.BatteryX.percentage) + "%)"
            text: "Branche le chargeur avant que le PC ne s'éteigne."
        }
        Components.HintBanner {
            visible: Services.BatteryX.hasBattery && Services.BatteryX.health > 0 && Services.BatteryX.health < 60
            title: "Batterie usée (" + Math.round(Services.BatteryX.health) + "% de sa capacité d'origine)"
            text: "L'autonomie est fortement réduite, pense à la faire remplacer."
        }
        Components.HintBanner {
            visible: Services.SystemStats.svcDown("power-profiles-daemon")
            title: "Profils d'énergie indisponibles"
            text: "Le service " + (Services.Distro.ostree ? "tuned-ppd" : "power-profiles-daemon") + " est arrêté ou absent (Super + P ne fonctionnera pas) :"
            command: Services.Distro.ostree ? "sudo systemctl enable --now tuned tuned-ppd"
                                            : "sudo pacman -S --needed power-profiles-daemon && sudo systemctl enable --now power-profiles-daemon"
        }

            // --- Valeur principale : titre, grosse valeur en %, jauge ---
            Components.GlassTile {
                id: chargeCard
                visible: Services.BatteryX.hasBattery
                width: parent.width
                height: chargeBig.implicitHeight + 28
                radius: Services.Theme.radius

                Components.BigValue {
                    id: chargeBig
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 16
                    label: Services.BatteryX.plugged ? "Batterie · " + Services.BatteryX.stateLabel : "Batterie"
                    text: Math.round(Services.BatteryX.percentage) + "%"
                    value: Services.BatteryX.percentage / 100
                    color: Services.BatteryX.plugged ? Services.Theme.success
                         : Services.BatteryX.percentage <= 20 ? Services.Theme.danger
                         : Services.BatteryX.percentage <= 40 ? Services.Theme.warning
                         : root.hue
                }
            }

            // --- Détails précis, en petit ---
            Grid {
                id: batteryDetails
                visible: Services.BatteryX.hasBattery
                width: parent.width
                columns: 3
                columnSpacing: 8
                Components.InfoBlock {
                    width: (batteryDetails.width - 16) / 3
                    label: "Santé"
                    value: Services.BatteryX.health > 0 ? Math.round(Services.BatteryX.health) + "%" : "—"
                }
                Components.InfoBlock {
                    width: (batteryDetails.width - 16) / 3
                    label: Services.BatteryX.charging ? "Plein dans" : "Restant"
                    value: root.remaining()
                }
                Components.InfoBlock {
                    width: (batteryDetails.width - 16) / 3
                    label: "Conso."
                    value: Services.BatteryX.energyRate.toFixed(1) + " W"
                }
            }

            // --- Carte profil énergétique ---
            Components.GlassTile {
                width: parent.width
                height: 96
                radius: Services.Theme.radius

                opacity: 0
                Component.onCompleted: opacity = 1   // fondu d'apparition
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                Column {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    Row {
                        id: profRow
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: Services.BatteryX.availableProfiles
                            delegate: Rectangle {
                                readonly property bool sel: modelData === Services.BatteryX.activeProfile
                                width: (profRow.width - profRow.spacing * (Services.BatteryX.availableProfiles.length - 1)) / Services.BatteryX.availableProfiles.length
                                height: 68; radius: Services.Theme.radiusS
                                color: sel ? root.hue : (pMa.containsMouse ? Qt.lighter(Services.Theme.bgAlt, 1.25) : Services.Theme.bgAlt)
                                Behavior on color { ColorAnimation { duration: 150 } }
                                Behavior on scale { NumberAnimation { duration: 100 } }
                                Column {
                                    anchors.centerIn: parent
                                    spacing: 3
                                    Text {
                                        text: root.profileIcon(modelData)
                                        font.pixelSize: 20
                                        color: parent.parent.sel ? Services.Theme.bg : Services.Theme.text
                                        anchors.horizontalCenter: parent.horizontalCenter
                                    }
                                    Text {
                                        text: root.profileLabel(modelData)
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: parent.parent.sel ? Services.Theme.bg : Services.Theme.text
                                        anchors.horizontalCenter: parent.horizontalCenter
                                    }
                                }
                                MouseArea {
                                    id: pMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        Services.BatteryX.setProfile(modelData);
                                        Services.BatteryRules.notifyManualChange();
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // --- Carte périphériques ---
            Components.GlassTile {
                visible: Services.BatteryX.peripherals.length > 0
                width: parent.width
                height: 30 + Services.BatteryX.peripherals.length * 44
                radius: Services.Theme.radius

                opacity: 0
                Component.onCompleted: opacity = 1   // fondu d'apparition
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                Column {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 8

                    Text { text: "Périphériques"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold }

                    Repeater {
                        // modèle = nombre de lignes : les délégués sont conservés et juste
                        // mis à jour quand la liste est rafraîchie (au lieu d'être tous
                        // détruits/recréés toutes les quelques secondes -> clignotement,
                        // survol perdu, animations de largeur jamais jouées).
                        model: (Services.BatteryX.peripherals || []).length
                        delegate: Row {
                            required property int index
                            readonly property var modelData: { const l = Services.BatteryX.peripherals || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                            width: parent.width
                            height: 32
                            spacing: 10

                            readonly property color pctColor: modelData.percentage <= 0.2 ? Services.Theme.danger : modelData.percentage <= 0.4 ? Services.Theme.warning : root.hue

                            Rectangle {
                                width: 30; height: 30; radius: Services.Theme.radiusS
                                color: Services.Theme.bgAlt
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    anchors.centerIn: parent
                                    text: Services.BatteryX.peripheralIcon(modelData.type)
                                    font.pixelSize: 13
                                    color: pctColor
                                }
                            }

                            Column {
                                width: parent.width - 40
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Row {
                                    width: parent.width
                                    Text {
                                        text: modelData.model || "Périphérique"
                                        color: Services.Theme.text
                                        font.pixelSize: 13
                                        width: parent.width - 34
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: Math.round(modelData.percentage * 100) + "%"
                                        color: pctColor
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                    }
                                }
                                Rectangle {
                                    width: parent.width; height: 4; radius: 2
                                    color: Services.Theme.bgAlt
                                    Rectangle {
                                        width: parent.width * modelData.percentage
                                        height: parent.height; radius: 2
                                        color: pctColor
                                        Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // --- Carte mode manuel ---
            Rectangle {
                visible: Services.BatteryX.hasBattery && Services.BatteryRules.manualOverride
                width: parent.width
                height: 44
                radius: Services.Theme.radius
                color: Qt.rgba(Services.Theme.warning.r, Services.Theme.warning.g, Services.Theme.warning.b, 0.14)

                opacity: 0
                Component.onCompleted: opacity = 1
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 10
                    spacing: 8

                    Text { text: "󰐊"; font.pixelSize: 13; color: Services.Theme.warning; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: "Mode manuel — règles suspendues"
                        color: Services.Theme.warning
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 100
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        width: reactivateLbl.implicitWidth + 16; height: 24; radius: Services.Theme.radiusS
                        anchors.verticalCenter: parent.verticalCenter
                        color: reactivateArea.containsMouse ? Qt.lighter(Services.Theme.warning, 1.15) : Services.Theme.warning
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Text { id: reactivateLbl; anchors.centerIn: parent; text: "Réactiver"; font.pixelSize: 11; font.weight: Font.Bold; color: Services.Theme.bg }
                        MouseArea {
                            id: reactivateArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Services.BatteryRules.setManualOverride(false)
                        }
                    }
                }
            }

            // --- Carte règles automatiques ---
            Components.GlassTile {
                visible: Services.BatteryX.hasBattery
                width: parent.width
                height: rulesCol.implicitHeight + 28
                radius: Services.Theme.radius
                opacity: Services.BatteryRules.manualOverride ? 0.5 : 1
                Behavior on opacity { NumberAnimation { duration: 200 } }

                Column {
                    id: rulesCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Column {
                        width: parent.width
                        spacing: 1
                        Text { text: "Règles automatiques"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold }
                        Text {
                            visible: Services.BatteryRules.rules.length > 1
                            text: "Priorité par ordre, au sein d'un même déclencheur"
                            color: Services.Theme.textDim
                            font.pixelSize: 11
                            opacity: 0.8
                        }
                    }

                    // --- règles existantes ---
                    Column {
                        width: parent.width
                        spacing: 4
                        visible: Services.BatteryRules.rules.length > 0

                        Repeater {
                            model: Services.BatteryRules.rules
                            delegate: Rectangle {
                                width: parent.width
                                height: 44
                                radius: Services.Theme.radiusS
                                readonly property bool isActive: Services.BatteryRules.isRuleActive(modelData)
                                color: isActive ? Qt.rgba(Services.Theme.success.r, Services.Theme.success.g, Services.Theme.success.b, 0.12) : Services.Theme.bgAlt
                                border.width: isActive ? 1 : 0
                                border.color: Qt.rgba(Services.Theme.success.r, Services.Theme.success.g, Services.Theme.success.b, 0.4)
                                Behavior on color { ColorAnimation { duration: 200 } }

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 6
                                    spacing: 8

                                    Rectangle {
                                        width: 20; height: 20; radius: Services.Theme.radiusS
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: Qt.rgba(root.hue.r, root.hue.g, root.hue.b, 0.16)
                                        Text {
                                            anchors.centerIn: parent
                                            text: index + 1
                                            color: root.hue
                                            font.pixelSize: 11; font.weight: Font.Bold
                                        }
                                    }

                                    Components.Switch {
                                        id: ruleSw
                                        anchors.verticalCenter: parent.verticalCenter
                                        tint: root.hue
                                        on: modelData.enabled
                                        onToggled: Services.BatteryRules.toggleRule(index)
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 20 - 40 - 30 - 44 - 32
                                        spacing: 1
                                        Row {
                                            width: parent.width
                                            spacing: 6
                                            Text {
                                                text: Services.BatteryRules.actionLabel(modelData.action, modelData.value, modelData.percent, modelData.trigger)
                                                color: modelData.enabled ? Services.Theme.text : Services.Theme.textDim
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                elide: Text.ElideRight
                                                width: isActive ? parent.width - 64 : parent.width
                                            }
                                            Row {
                                                visible: isActive
                                                spacing: 3
                                                anchors.verticalCenter: parent.verticalCenter
                                                Rectangle {
                                                    width: 6; height: 6; radius: 3
                                                    color: Services.Theme.success
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    SequentialAnimation on opacity {
                                                        loops: Animation.Infinite
                                                        NumberAnimation { from: 1; to: 0.3; duration: 700 }
                                                        NumberAnimation { from: 0.3; to: 1; duration: 700 }
                                                    }
                                                }
                                                Text {
                                                    text: "En cours"
                                                    color: Services.Theme.success
                                                    font.pixelSize: 11
                                                    font.weight: Font.Bold
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }
                                            }
                                        }
                                        Row {
                                            spacing: 4
                                            Text {
                                                text: Services.BatteryRules.triggerLabel(modelData.trigger)
                                                color: modelData.enabled ? Services.Theme.accent3 : Services.Theme.textDim
                                                font.pixelSize: 11
                                            }
                                            Text {
                                                visible: Services.BatteryRules.notifyBadgeLabel(modelData).length > 0
                                                text: "· " + Services.BatteryRules.notifyBadgeLabel(modelData)
                                                color: modelData.enabled ? Services.Theme.warning : Services.Theme.textDim
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                                width: Math.max(0, Math.min(implicitWidth, parent.parent.width - x))
                                            }
                                            Text {
                                                visible: modelData.continueChain === true
                                                text: "· →"
                                                color: modelData.enabled ? Services.Theme.success : Services.Theme.textDim
                                                font.pixelSize: 11
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2
                                        Text {
                                            text: "▲"
                                            font.pixelSize: 11
                                            color: index === 0 ? Services.Theme.textDim : (upArea.containsMouse ? root.hue : Services.Theme.text)
                                            opacity: index === 0 ? 0.3 : 1
                                            Behavior on color { ColorAnimation { duration: 120 } }
                                            MouseArea {
                                                id: upArea
                                                anchors.fill: parent
                                                anchors.margins: -4
                                                enabled: index > 0
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: Services.BatteryRules.moveRule(index, "up")
                                            }
                                        }
                                        Text {
                                            text: "▼"
                                            font.pixelSize: 11
                                            color: index === Services.BatteryRules.rules.length - 1 ? Services.Theme.textDim : (downArea.containsMouse ? root.hue : Services.Theme.text)
                                            opacity: index === Services.BatteryRules.rules.length - 1 ? 0.3 : 1
                                            Behavior on color { ColorAnimation { duration: 120 } }
                                            MouseArea {
                                                id: downArea
                                                anchors.fill: parent
                                                anchors.margins: -4
                                                enabled: index < Services.BatteryRules.rules.length - 1
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: Services.BatteryRules.moveRule(index, "down")
                                            }
                                        }
                                    }

                                    Text {
                                        text: "✕"
                                        color: rmArea.containsMouse ? Services.Theme.danger : Services.Theme.textDim
                                        font.pixelSize: 13
                                        anchors.verticalCenter: parent.verticalCenter
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                        MouseArea {
                                            id: rmArea
                                            anchors.fill: parent
                                            anchors.margins: -8
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: Services.BatteryRules.removeRule(index)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: Services.BatteryRules.rules.length > 0
                        width: parent.width; height: 1
                        color: Qt.rgba(Services.Theme.text.r, Services.Theme.text.g, Services.Theme.text.b, 0.08)
                    }

                    // --- formulaire de création ---
                    Column {
                        width: parent.width
                        spacing: 8

                        Text { text: "Nouvelle règle"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }

                        // déclencheur
                        Row {
                            spacing: 6
                            Item {
                                id: triggerSel
                                property string value: "plug"
                            }
                            Repeater {
                                model: [
                                    { v: "plug", l: "󰂄  Branchement" },
                                    { v: "unplug", l: "󰂎  Débranchement" },
                                    { v: "threshold", l: "󰁻  Seuil" }
                                ]
                                delegate: Rectangle {
                                    readonly property bool sel: triggerSel.value === modelData.v
                                    width: trigLbl.implicitWidth + 14; height: 24; radius: Services.Theme.radiusS
                                    color: sel ? Qt.rgba(Services.Theme.accent3.r, Services.Theme.accent3.g, Services.Theme.accent3.b, 0.2) : Services.Theme.bgAlt
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    Text {
                                        id: trigLbl
                                        anchors.centerIn: parent
                                        text: modelData.l
                                        font.pixelSize: 11
                                        font.weight: (parent.sel) ? Font.Bold : Font.Medium
                                        color: parent.sel ? Services.Theme.accent3 : Services.Theme.textDim
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: triggerSel.value = modelData.v }
                                }
                            }
                        }

                        // seuil (uniquement si trigger = threshold)
                        Row {
                            visible: triggerSel.value === "threshold"
                            spacing: 8
                            Text { text: "Si batterie <"; color: Services.Theme.text; font.pixelSize: 12; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                            Rectangle {
                                width: 44; height: 26; radius: Services.Theme.radiusS
                                color: Services.Theme.bgAlt
                                anchors.verticalCenter: parent.verticalCenter
                                TextInput {
                                    id: thresholdInput
                                    font.family: Services.Theme.fontFamily
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    text: "25"
                                    color: Services.Theme.text
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    horizontalAlignment: TextInput.AlignHCenter
                                    verticalAlignment: TextInput.AlignVCenter
                                    validator: IntValidator { bottom: 1; top: 99 }
                                    selectByMouse: true
                                }
                            }
                            Text { text: "%"; color: Services.Theme.text; font.pixelSize: 12; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                        }

                        // action
                        Row {
                            spacing: 6
                            Item {
                                id: actionTypeSel
                                property string value: "profile"
                            }
                            Rectangle {
                                readonly property bool sel: actionTypeSel.value === "profile"
                                width: actProfileLbl.implicitWidth + 16; height: 26; radius: Services.Theme.radiusS
                                color: sel ? root.hue : Services.Theme.bgAlt
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text { id: actProfileLbl; anchors.centerIn: parent; text: "󰾆  Profil"; font.pixelSize: 12; font.weight: (parent.sel) ? Font.Bold : Font.Medium; color: parent.sel ? Services.Theme.bg : Services.Theme.text }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: actionTypeSel.value = "profile" }
                            }
                            Rectangle {
                                readonly property bool sel: actionTypeSel.value === "notify"
                                width: actNotifyLbl.implicitWidth + 16; height: 26; radius: Services.Theme.radiusS
                                color: sel ? root.hue : Services.Theme.bgAlt
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text { id: actNotifyLbl; anchors.centerIn: parent; text: "󰂚  Notification"; font.pixelSize: 12; font.weight: (parent.sel) ? Font.Bold : Font.Medium; color: parent.sel ? Services.Theme.bg : Services.Theme.text }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: actionTypeSel.value = "notify" }
                            }
                        }

                        // valeur de l'action : profil OU message notification
                        Row {
                            visible: actionTypeSel.value === "profile"
                            spacing: 6
                            Item {
                                id: profileValSel
                                property string value: "power-saver"
                            }
                            Repeater {
                                model: ["performance", "balanced", "power-saver"]
                                delegate: Rectangle {
                                    readonly property bool sel: profileValSel.value === modelData
                                    width: pvLbl.implicitWidth + 12; height: 22; radius: Services.Theme.radiusS
                                    color: sel ? root.hue : Services.Theme.bgAlt
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    Text {
                                        id: pvLbl
                                        anchors.centerIn: parent
                                        text: modelData === "performance" ? "Perf" : modelData === "power-saver" ? "Éco" : "Équilibré"
                                        font.pixelSize: 11
                                        font.weight: (parent.sel) ? Font.Bold : Font.Medium
                                        color: parent.sel ? Services.Theme.bg : Services.Theme.text
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: profileValSel.value = modelData }
                                }
                            }
                        }

                        Rectangle {
                            visible: actionTypeSel.value === "notify"
                            width: parent.width; height: 30; radius: Services.Theme.radiusS
                            color: Services.Theme.bgAlt
                            TextInput {
                                id: notifyMsgInput
                                font.family: Services.Theme.fontFamily
                                anchors.fill: parent
                                anchors.margins: 8
                                text: ""
                                color: Services.Theme.text
                                font.pixelSize: 12
                                verticalAlignment: TextInput.AlignVCenter
                                selectByMouse: true
                                clip: true
                            }
                            Text {
                                visible: notifyMsgInput.text.length === 0
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Message (optionnel)"
                                color: Services.Theme.textDim
                                font.pixelSize: 11
                            }
                        }

                        // notification additionnelle : disponible uniquement si
                        // l'action principale n'est pas déjà une notification
                        Column {
                            visible: actionTypeSel.value === "profile"
                            width: parent.width
                            spacing: 6

                            Row {
                                spacing: 8
                                Components.Switch {
                                    id: notifyTooToggle
                                    property bool checked: false
                                    anchors.verticalCenter: parent.verticalCenter
                                    tint: Services.Theme.accent3
                                    on: checked
                                    onToggled: checked = !checked
                                }
                                Text { text: "󰂚  Notifier aussi"; color: Services.Theme.text; font.pixelSize: 12; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                            }

                            Rectangle {
                                visible: notifyTooToggle.checked
                                width: parent.width; height: 30; radius: Services.Theme.radiusS
                                color: Services.Theme.bgAlt
                                TextInput {
                                    id: notifyTooMsgInput
                                    font.family: Services.Theme.fontFamily
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    text: ""
                                    color: Services.Theme.text
                                    font.pixelSize: 12
                                    verticalAlignment: TextInput.AlignVCenter
                                    selectByMouse: true
                                    clip: true
                                }
                                Text {
                                    visible: notifyTooMsgInput.text.length === 0
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Message de la notification (optionnel)"
                                    color: Services.Theme.textDim
                                    font.pixelSize: 11
                                }
                            }
                        }

                        // continuer la chaîne : si activé, une règle suivante du
                        // même déclencheur pourra aussi s'exécuter ce cycle
                        // (au lieu du comportement "sinon-si" par défaut) —
                        // utile pour enchaîner plusieurs actions sans les
                        // dupliquer et sans double notification.
                        Row {
                            width: parent.width
                            spacing: 8
                            Components.Switch {
                                id: continueChainToggle
                                property bool checked: false
                                anchors.verticalCenter: parent.verticalCenter
                                tint: root.hue
                                on: checked
                                onToggled: checked = !checked
                            }
                            Column {
                                width: parent.width - 40 - 8
                                spacing: 0
                                Text { text: "Laisser passer la règle suivante"; color: Services.Theme.text; font.pixelSize: 12; font.weight: Font.Bold }
                                Text { text: "sinon, la première qui matche arrête les autres"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            }
                        }

                        // bouton ajouter
                        Rectangle {
                            width: parent.width; height: 28; radius: Services.Theme.radiusS
                            color: addArea.containsMouse ? Qt.lighter(root.hue, 1.15) : root.hue
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text { anchors.centerIn: parent; text: "Ajouter la règle"; font.pixelSize: 12; font.weight: Font.Bold; color: Services.Theme.bg }
                            MouseArea {
                                id: addArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const t = parseInt(thresholdInput.text) || 25;
                                    const action = actionTypeSel.value;
                                    const value = action === "profile" ? profileValSel.value : notifyMsgInput.text;
                                    const notifyToo = action === "profile" && notifyTooToggle.checked;
                                    const notifyMsg = notifyToo ? notifyTooMsgInput.text : "";
                                    Services.BatteryRules.addRule(triggerSel.value, t, action, value, notifyToo, notifyMsg, continueChainToggle.checked);
                                    if (action === "notify") notifyMsgInput.text = "";
                                    if (notifyToo) notifyTooMsgInput.text = "";
                                    notifyTooToggle.checked = false;
                                    continueChainToggle.checked = false;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
