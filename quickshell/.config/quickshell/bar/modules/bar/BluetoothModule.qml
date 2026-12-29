import QtQuick
import Quickshell.Bluetooth
import qs.components as Components
import qs.services as Services
import qs.ui
Components.Pill {
    id: root
    hue: Services.Theme.periwinkle
    implicitWidth: row.implicitWidth + 20
    active: Services.PopupManager.isOpenFor(root)
    onClicked: Services.PopupManager.toggleFor(root, bluetoothPanelComponent, Services.Theme.menuS)
    Connections {
        target: Services.PopupManager
        function onMenuRequested(name) {
            if (name === "bluetooth") Services.PopupManager.openFor(root, bluetoothPanelComponent, Services.Theme.menuS);
        }
    }

    readonly property var connectedDevice: {
        const devs = Services.Network.btDevices;
        for (const d of devs) if (d.connected) return d;
        return null;
    }
    tip: ({
        title: !Services.Network.btEnabled ? "Bluetooth désactivé" : "Bluetooth",
        rows: !Services.Network.btEnabled ? [] :
              root.connectedCount === 0 ? [["Connectés", "aucun appareil"]] :
              Services.Network.btDevices.filter(d => d.connected).map(d => [root.deviceTypeLabel(d),
                  d.name + ((d.batteryAvailable ?? false) ? "  · " + Math.round(d.battery * 100) + " %" : "")])
    })

    readonly property int connectedCount: Services.Network.btDevices.filter(d => d.connected).length

    // mappe le nom d'icône freedesktop standard (exposé nativement par
    // l'API Bluetooth de Quickshell) vers une glyphe Nerd Font adaptée
    // au type réel de l'appareil, au lieu d'une icône générique unique.
    function deviceIcon(device) {
        const icon = (device.icon || "").toLowerCase();
        if (icon.includes("headset") || icon.includes("headphone")) return "󰋋";
        if (icon.includes("audio") || icon.includes("speaker")) return "󰓃";
        if (icon.includes("mouse")) return "󰦋";
        if (icon.includes("keyboard")) return "󰌌";
        if (icon.includes("phone")) return "󰄜";
        if (icon.includes("gaming") || icon.includes("controller")) return "󰊴";
        if (icon.includes("watch")) return "󰖉";
        if (icon.includes("display") || icon.includes("monitor")) return "󰍹";
        if (icon.includes("printer")) return "󰐪";
        return "󰂱";
    }

    // libellé texte du type d'appareil, affiché en sous-titre
    function deviceTypeLabel(device) {
        const icon = (device.icon || "").toLowerCase();
        if (icon.includes("headset") || icon.includes("headphone")) return "Casque";
        if (icon.includes("audio") || icon.includes("speaker")) return "Enceinte";
        if (icon.includes("mouse")) return "Souris";
        if (icon.includes("keyboard")) return "Clavier";
        if (icon.includes("phone")) return "Téléphone";
        if (icon.includes("gaming") || icon.includes("controller")) return "Manette";
        if (icon.includes("watch")) return "Montre";
        if (icon.includes("display") || icon.includes("monitor")) return "Écran";
        if (icon.includes("printer")) return "Imprimante";
        return "Appareil";
    }

    // connectés en premier, puis appairés, puis simplement détectés
    readonly property var sortedDevices: {
        const devs = Services.Network.btDevices.slice();
        devs.sort((a, b) => {
            const rank = (d) => d.connected ? 0 : (d.paired ?? true) ? 1 : 2;
            return rank(a) - rank(b);
        });
        return devs;
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        // Icône seule : éteint = barrée grisée ; connecté = type d'appareil
        // (casque, souris…). Noms et batteries sont dans l'info-bulle.
        Text {
            text: !Services.Network.btEnabled ? "󰂲" : root.connectedDevice ? root.deviceIcon(root.connectedDevice) : "󰂯"
            font.pixelSize: 14
            color: Services.Network.btEnabled ? root.iconColor : Services.Theme.textDim
            opacity: Services.Network.btEnabled ? 1 : 0.6
        }
    }

    Component {
        id: bluetoothPanelComponent
        Column {
        width: 292
        spacing: 12
        Component.onDestruction: Services.Network.stopBtDiscovery()

            Components.PanelHeader {
                accentColor: root.hue
                kicker: "Bluetooth"
                title: !Services.Network.btEnabled ? "Désactivé"
                     : root.connectedCount === 1 ? root.connectedDevice.name
                     : root.connectedCount > 1 ? root.connectedCount + " connectés" : "Aucun connecté"
                sub: !Services.Network.btEnabled || Services.Network.btDevices.length === 0 ? ""
                     : Services.Network.btDevices.length + (Services.Network.btDevices.length > 1 ? " appareils en tout" : " appareil en tout")
                // recherche : seulement si le Bluetooth est actif
                Components.RoundButton {
                    visible: Services.Network.btEnabled
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰑐"; name: "Rechercher des appareils"
                    tone: root.hue
                    spinning: Services.Network.btDiscovering
                    onActivated: Services.Network.toggleBtDiscovery()
                }
                Components.Switch {
                    anchors.verticalCenter: parent.verticalCenter
                    tint: root.hue
                    on: Services.Network.btEnabled
                    onToggled: Services.Network.toggleBluetooth()
                }
            }

        Components.HintBanner {
            // bloqué par rfkill : l'adaptateur existe toujours, mais l'allumer échoue
            readonly property bool blocked: Services.Network.btAdapter?.state === BluetoothAdapterState.Blocked
            visible: blocked || (Services.SystemStats.warmedUp && Services.Network.btAdapter === null)
            critical: true
            title: blocked ? "Bluetooth bloqué" : "Aucun adaptateur Bluetooth"
            text: blocked ? "L'adaptateur est bloqué (mode avion ou rfkill). Essaie :"
                : "Le service bluetooth est arrêté, l'adaptateur est bloqué (rfkill) ou absent (clé USB débranchée). Essaie :"
            command: "sudo systemctl enable --now bluetooth && rfkill unblock bluetooth"
        }

            // --- échec de connexion ---
            Rectangle {
                visible: Services.Network.btError.length > 0
                width: parent.width
                height: btErr.implicitHeight + 20
                radius: Services.Theme.radiusS
                color: Qt.rgba(Services.Theme.danger.r, Services.Theme.danger.g, Services.Theme.danger.b, 0.15)
                Text {
                    id: btErr
                    anchors.fill: parent; anchors.margins: 10
                    text: Services.Network.btError
                    color: Services.Theme.danger
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                }
            }

            // --- Liste des appareils, en pilules fluides ---
            Column {
                visible: Services.Network.btEnabled && Services.Network.btDevices.length > 0
                width: parent.width
                spacing: 8

                Repeater {
                    // modèle = nombre de lignes : les délégués sont conservés et juste
                    // mis à jour quand la liste est rafraîchie (au lieu d'être tous
                    // détruits/recréés toutes les quelques secondes -> clignotement,
                    // survol perdu, animations de largeur jamais jouées).
                    model: (root.sortedDevices || []).length
                    delegate: Rectangle {
                        required property int index
                        readonly property var modelData: { const l = root.sortedDevices || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                        id: card
                        width: parent.width
                        height: 60
                        radius: Services.Theme.radius
                        color: Services.Theme.surface
                        Behavior on color { ColorAnimation { duration: 200 } }


                        opacity: 0
                        Component.onCompleted: entranceTimer.start()
                        Timer {
                            id: entranceTimer
                            interval: index * 40
                            onTriggered: card.opacity = 1
                        }
                        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 11
                            anchors.rightMargin: 10
                            spacing: 10

                            Components.IconBadge {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 38
                                icon: root.deviceIcon(modelData)
                                on: modelData.connected
                                tone: modelData.connected ? root.hue : Services.Theme.textDim
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 38 - 26 - 20
                                spacing: 3
                                Text {
                                    text: modelData.name
                                    color: Services.Theme.text
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                    width: parent.width
                                }
                                Row {
                                    width: parent.width
                                    spacing: 4
                                    Rectangle {
                                        visible: modelData.connected
                                        width: 6; height: 6; radius: 3
                                        color: Services.Theme.success
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        readonly property bool busy: Services.Network.btPending === modelData
                                        text: (modelData.connected ? "Connecté" : modelData.pairing ? "Appairage…" : busy ? "Connexion…"
                                               : modelData.paired ? "Appuyer pour connecter" : "Appuyer pour appairer") + " · " + root.deviceTypeLabel(modelData)
                                        color: Services.Theme.textDim
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        width: parent.width - 10
                                    }
                                }
                                // jauge batterie visuelle, uniquement si dispo
                                Row {
                                    visible: modelData.connected && modelData.batteryAvailable
                                    spacing: 5
                                    width: parent.width

                                    readonly property color battColor: modelData.battery <= 0.2 ? Services.Theme.danger : modelData.battery <= 0.4 ? Services.Theme.warning : Services.Theme.success

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 60; height: 4; radius: 2
                                        color: Services.Theme.bgAlt
                                        Rectangle {
                                            width: parent.width * modelData.battery
                                            height: parent.height; radius: 2
                                            color: parent.parent.battColor
                                            Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                    Text {
                                        text: Math.round(modelData.battery * 100) + "%"
                                        color: parent.battColor
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }

                            // bouton oublier, séparé du clic principal connecter/déconnecter —
                            // n'a de sens que pour un appareil déjà appairé, pas pour un
                            // appareil juste détecté en scan qu'on n'a jamais connecté
                            Rectangle {
                                id: forgetBtn
                                // premier clic = demande de confirmation (3 s)
                                // mémorisée par adresse : la ligne peut changer d'appareil
                                // si la liste est retriée entre les deux clics
                                property string armedFor: ""
                                property double armedAt: 0   // un double-clic ne vaut pas confirmation
                                readonly property bool armed: armedFor !== "" && armedFor === modelData.address
                                Timer { id: forgetDisarm; interval: 3000; onTriggered: forgetBtn.armedFor = "" }
                                visible: modelData.paired ?? true
                                width: 26; height: 26; radius: Services.Theme.radiusS
                                anchors.verticalCenter: parent.verticalCenter
                                color: armed || forgetArea.containsMouse ? Qt.rgba(Services.Theme.danger.r, Services.Theme.danger.g, Services.Theme.danger.b, 0.16) : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: forgetBtn.armed ? "󰀦" : "󰩹"
                                    font.pixelSize: 13
                                    color: forgetBtn.armed || forgetArea.containsMouse ? Services.Theme.danger : Services.Theme.textDim
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                }
                                MouseArea {
                                    id: forgetArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!forgetBtn.armed) { forgetBtn.armedFor = modelData.address; forgetBtn.armedAt = Date.now(); forgetDisarm.restart(); }
                                        else if (Date.now() - forgetBtn.armedAt > 500) { forgetBtn.armedFor = ""; Services.Network.forgetBt(modelData); }
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: btMouse
                            anchors.fill: parent
                            anchors.rightMargin: forgetBtn.visible ? 40 : 0   // laisse libre le bouton « oublier »
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modelData.connected ? Services.Network.disconnectBt(modelData) : Services.Network.connectBt(modelData)
                        }
                    }
                }
            }

            // --- État vide ---
            Column {
                visible: Services.Network.btEnabled && Services.Network.btDevices.length === 0
                width: parent.width
                spacing: 10
                topPadding: 22
                bottomPadding: 6

                Text {
                    text: "󰂲"
                    font.pixelSize: 28
                    color: Services.Theme.textDim
                    opacity: 0.6
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "Aucun appareil détecté"
                    color: Services.Theme.textDim
                    font.pixelSize: 13
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: emptyScanLbl.implicitWidth + 26; height: 30; radius: Services.Theme.radiusS
                    color: emptyScanArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            text: "󰑐"
                            font.pixelSize: 12
                            color: Services.Network.btDiscovering ? root.hue : Services.Theme.text
                            RotationAnimator on rotation {
                                running: Services.Network.btDiscovering
                                loops: Animation.Infinite
                                from: 0; to: 360
                                duration: 1200
                            }
                        }
                        Text { id: emptyScanLbl; text: Services.Network.btDiscovering ? "Recherche…" : "Rechercher"; font.pixelSize: 12; font.weight: Font.Bold; color: Services.Theme.text }
                    }
                    MouseArea {
                        id: emptyScanArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Services.Network.toggleBtDiscovery()
                    }
                }
            }
        }
    }
}
