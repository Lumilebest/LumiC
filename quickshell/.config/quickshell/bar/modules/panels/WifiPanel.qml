import QtQuick
import QtQuick.Controls
import qs.services as Services
import qs.components as Components
import qs.ui
Item {
    id: root
    implicitHeight: col.implicitHeight

    // ssid actuellement déplié pour saisie du mot de passe / actions
    property string expandedSsid: ""
    // Mot de passe en cours de frappe et son réseau. Gardé ici et non dans la
    // ligne : la liste se retrie pendant le scan et les lignes changent de réseau.
    property string typedPassword: ""
    property string typedSsid: ""
    onExpandedSsidChanged: if (expandedSsid !== typedSsid) { typedPassword = ""; typedSsid = ""; }
    // WPA : 8 à 63 caractères, ou la clé brute de 64 chiffres hexadécimaux
    function passwordOk(kind, s) {
        return kind === "psk" ? (s.length >= 8 && s.length <= 63) || /^[0-9a-f]{64}$/i.test(s) : s.length > 0;
    }
    function submitPassword(net) {
        if (typedSsid !== net.ssid || !passwordOk(net.kind, typedPassword)) return;
        Services.Network.connectTo(net.ssid, typedPassword);
        expandedSsid = "";
    }

    // Page affichée à la place de la liste : "" | "join" | "options"
    property string page: ""
    property string pageSsid: ""       // vide sur "join" = réseau masqué
    property string pageKind: "psk"
    property bool pageKnown: false
    function openPage(name, net) {
        pageSsid = net?.ssid ?? "";
        pageKind = net?.kind ?? "psk";
        pageKnown = net?.known ?? false;
        expandedSsid = "";
        page = name;
    }
    readonly property bool listVisible: Services.Network.wifiEnabled && page === ""

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 12

        Components.HintBanner {
            visible: Services.SystemStats.lacks("nmcli")
            critical: true
            title: "NetworkManager est introuvable"
            text: "Impossible de gérer le Wi-Fi sans NetworkManager :"
            command: "sudo pacman -S networkmanager"
        }
        Components.HintBanner {
            visible: !Services.SystemStats.lacks("nmcli") && Services.SystemStats.svcDown("NetworkManager")
            critical: true
            title: "NetworkManager n'est pas lancé"
            text: "Le service réseau est arrêté, le Wi-Fi ne peut ni scanner ni se connecter :"
            command: "sudo systemctl enable --now NetworkManager"
        }

        // --- Bandeau Ethernet actif : visible même si le WiFi est
        // désactivé, la connexion filaire est indépendante ---
        Rectangle {
            visible: Services.Network.isEthernetActive && !Services.Network.activeUsb
            width: parent.width
            height: 36
            radius: Services.Theme.radiusS
            color: Qt.rgba(Services.Theme.success.r, Services.Theme.success.g, Services.Theme.success.b, 0.14)

            Row {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                Text { text: "󰈀"; color: Services.Theme.success; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: "Ethernet actif · " + Services.Network.activeInterface
                    color: Services.Theme.success
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 80
                    elide: Text.ElideRight
                }
                Text {
                    text: Services.Network.formatRate(Services.Network.downKBps) + " ↓"
                    color: Services.Theme.success
                    font.pixelSize: 11
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        // --- Réseaux par câble USB : téléphone en partage de connexion, adaptateur ---
        Repeater {
            // modèle = nombre de lignes : elles sont mises à jour, pas recréées
            model: Services.Network.usbNetworks.length
            delegate: Components.GlassTile {
                id: usbTile
                required property int index
                readonly property var net: Services.Network.usbNetworks[index] ?? ({ iface: "", label: "", phone: false, connected: false, busy: false, hasLink: false, active: false })
                width: col.width
                height: Math.max(60, usbText.implicitHeight + 22)

                Components.IconBadge {
                    id: usbIcon
                    anchors.left: parent.left; anchors.leftMargin: 11
                    anchors.verticalCenter: parent.verticalCenter
                    size: 38
                    icon: usbTile.net.phone ? "󰄜" : "󰕓"
                    on: usbTile.net.active
                    tone: usbTile.net.connected ? Services.Theme.popupAccent : Services.Theme.textDim
                }
                Column {
                    id: usbText
                    anchors.left: usbIcon.right; anchors.leftMargin: 10
                    anchors.right: usbBtn.visible ? usbBtn.left : parent.right; anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Text {
                        width: parent.width
                        text: usbTile.net.label
                        textFormat: Text.PlainText
                        color: Services.Theme.text
                        font.pixelSize: 13; font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: usbTile.net.busy ? "Connexion par USB…"
                            : usbTile.net.active ? "USB · ↓ " + Services.Network.formatRate(Services.Network.downKBps) + "  ↑ " + Services.Network.formatRate(Services.Network.upKBps)
                            : usbTile.net.connected ? "USB · connecté, en réserve"
                            : usbTile.net.hasLink ? "USB · non connecté"
                            : usbTile.net.phone ? "Active le partage de connexion sur le téléphone"
                            : "Câble réseau débranché"
                        color: Services.Theme.textDim
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                    }
                }
                Components.SoftButton {
                    id: usbBtn
                    visible: usbTile.net.connected || usbTile.net.hasLink
                    enabledBtn: !usbTile.net.busy
                    anchors.right: parent.right; anchors.rightMargin: 11
                    anchors.verticalCenter: parent.verticalCenter
                    label: usbTile.net.connected ? "Déconnecter" : "Connecter"
                    tone: usbTile.net.connected ? Services.Theme.danger : Services.Theme.text
                    onActivated: Services.Network.setUsbConnected(usbTile.net.iface, !usbTile.net.connected)
                }
            }
        }
        Text {
            visible: Services.Network.usbError.length > 0
            width: parent.width
            leftPadding: 8
            text: Services.Network.usbError
            textFormat: Text.PlainText
            color: Services.Theme.danger
            font.pixelSize: 12
            wrapMode: Text.Wrap
        }

        // --- Portail captif : connecté, mais page d'accueil à valider ---
        Rectangle {
            visible: Services.Network.captivePortal
            width: parent.width
            height: 48
            radius: Services.Theme.radiusS
            color: Qt.rgba(Services.Theme.warning.r, Services.Theme.warning.g, Services.Theme.warning.b, 0.14)
            Text {
                anchors.left: parent.left; anchors.leftMargin: 12
                anchors.right: portalBtn.left; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                text: "Ce réseau demande une connexion par page web"
                color: Services.Theme.warning
                font.pixelSize: 12; font.weight: Font.Bold
                wrapMode: Text.Wrap
            }
            Components.SoftButton {
                id: portalBtn
                anchors.right: parent.right; anchors.rightMargin: 9
                anchors.verticalCenter: parent.verticalCenter
                width: implicitWidth; height: implicitHeight
                filled: true
                tone: Services.Theme.warning
                label: "Ouvrir"
                onActivated: { Services.Network.openPortal(); Services.PopupManager.close(); }
            }
        }

        // --- En-tête : réseau courant + interrupteur ---
        Components.PanelHeader {
            kicker: "Wi-Fi"
            title: !Services.Network.wifiEnabled ? "Désactivé" : Services.Network.currentSsid || "Non connecté"
            sub: Services.Network.currentSsid ? "Connecté · " + (Services.Network.localIp || "sans adresse") : ""
            Components.Switch {
                anchors.verticalCenter: parent.verticalCenter
                on: Services.Network.wifiEnabled
                onToggled: Services.Network.toggleWifi()
            }
        }

        // --- Réseau courant : signal, débits, déconnexion ---
        Components.GlassTile {
            visible: root.listVisible && Services.Network.currentSsid.length > 0
            width: parent.width
            height: 116
            readonly property color sigTone: Services.Network.signalStrength < 25 ? Services.Theme.warning : Services.Theme.popupAccent

            Row {
                id: liveRow
                x: 16; y: 14
                width: parent.width - 32
                Repeater {
                    model: 3
                    delegate: Column {
                        required property int index
                        width: liveRow.width / 3
                        Text { text: ["Signal", "↓ Réception", "↑ Envoi"][index]; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                        Text {
                            text: index === 0 ? Services.Network.signalStrength + "%" : Services.Network.formatRate(index === 1 ? Services.Network.downKBps : Services.Network.upKBps)
                            color: Services.Theme.text; font.pixelSize: 18; font.weight: Font.Bold
                        }
                    }
                }
            }
            Rectangle {
                id: sigTrack
                anchors.left: parent.left; anchors.leftMargin: 16
                anchors.right: dcBtn.left; anchors.rightMargin: 16
                anchors.verticalCenter: dcBtn.verticalCenter
                height: 6; radius: 3
                color: Services.Theme.bgAlt
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, Services.Network.signalStrength / 100))
                    height: parent.height; radius: 3
                    color: sigTrack.parent.sigTone
                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                }
            }
            Components.SoftButton {
                id: dcBtn
                anchors.right: parent.right; anchors.rightMargin: 14
                anchors.bottom: parent.bottom; anchors.bottomMargin: 14
                label: "Déconnecter"
                tone: Services.Theme.danger
                onActivated: Services.Network.disconnectCurrent()
            }
        }

        // --- Bandeau d'erreur ---
        Rectangle {
            visible: Services.Network.connectError.length > 0
            width: parent.width
            height: errLbl.implicitHeight + 20
            radius: Services.Theme.radiusS
            color: Qt.rgba(Services.Theme.danger.r, Services.Theme.danger.g, Services.Theme.danger.b, 0.15)

            Text {
                id: errLbl
                anchors.fill: parent
                anchors.margins: 10
                text: Services.Network.connectError
                color: Services.Theme.danger
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }
        }

        // --- Page : formulaire de connexion ou réglages d'un réseau ---
        Row {
            visible: Services.Network.wifiEnabled && root.page !== ""
            width: parent.width
            spacing: 8
            Components.IconButton {
                id: backBtn
                icon: "󰁍"
                onClicked: root.page = ""
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - backBtn.width - 8
                text: root.pageSsid || "Réseau masqué"
                color: Services.Theme.text
                font.pixelSize: 14; font.weight: Font.Bold
                elide: Text.ElideRight
            }
        }
        Loader {
            visible: active
            active: Services.Network.wifiEnabled && root.page !== ""
            width: parent.width
            sourceComponent: root.page === "options" ? optionsPage : joinPage
        }
        Component {
            id: joinPage
            WifiJoinForm {
                ssid: root.pageSsid
                kind: root.pageKind
                replace: root.pageKnown
                onDone: root.page = ""
            }
        }
        Component {
            id: optionsPage
            WifiOptions {
                ssid: root.pageSsid
                enterprise: root.pageKind.startsWith("eap")
                onEditCredentials: root.page = "join"
            }
        }

        // --- Titre + bouton rescan ---
        Row {
            visible: root.listVisible
            width: parent.width
            spacing: 8

            Text {
                text: "Réseaux disponibles"
                color: Services.Theme.textDim
                font.pixelSize: 12; font.weight: Font.Bold
                leftPadding: 8
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - rescanBtn.width - parent.spacing
            }

            Rectangle {
                id: rescanBtn
                width: rescanRow.implicitWidth + 20; height: 22; radius: Services.Theme.radiusS
                anchors.verticalCenter: parent.verticalCenter
                color: rescanArea.containsMouse ? Services.Theme.surfaceHi : Services.Theme.bgAlt
                Behavior on color { ColorAnimation { duration: 120 } }
                Row {
                    id: rescanRow
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                        text: "󰑐"
                        font.pixelSize: 11
                        color: Services.Theme.textDim
                        RotationAnimator on rotation {
                            running: Services.Network.scanning
                            loops: Animation.Infinite
                            from: 0; to: 360
                            duration: 900
                        }
                    }
                    Text { id: rescanLbl; text: "Actualiser"; font.pixelSize: 11; font.weight: Font.Bold; color: Services.Theme.textDim }
                }
                MouseArea {
                    id: rescanArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Services.Network.scan()
                }
            }
        }

        // --- Carte réseaux disponibles ---
        Components.GlassCard {
            visible: root.listVisible
            width: parent.width
            height: Services.Network.availableNetworks.length === 0 ? 110 : Math.min(netCol.implicitHeight, 300)
            radius: Services.Theme.radius
            elevated: false
            glassOpacity: 0   // pas de carte englobante : chaque réseau est sa tuile

            // --- État vide : aucun réseau détecté ---
            Column {
                visible: Services.Network.availableNetworks.length === 0
                anchors.centerIn: parent
                spacing: 8
                Text {
                    text: "󰤭"
                    font.pixelSize: 28
                    color: Services.Theme.textDim
                    opacity: 0.6
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: Services.Network.scanning ? "Recherche des réseaux…" : "Aucun réseau détecté"
                    color: Services.Theme.textDim
                    font.pixelSize: 12
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }

            Flickable {
                id: netFlick
                anchors.fill: parent
                contentHeight: netCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: netCol
                    width: parent.width
                    spacing: 4

                    Repeater {
                        // modèle = nombre de lignes : les délégués sont conservés et juste
                        // mis à jour quand la liste est rafraîchie (au lieu d'être tous
                        // détruits/recréés toutes les quelques secondes -> clignotement,
                        // survol perdu, animations de largeur jamais jouées).
                        model: (Services.Network.availableNetworks || []).length
                        delegate: Rectangle {
                            required property int index
                            readonly property var modelData: { const l = Services.Network.availableNetworks || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                            id: netCard
                            readonly property int sig: modelData.signal
                            readonly property bool expanded: root.expandedSsid === modelData.ssid
                            onExpandedChanged: {
                                pwInput.text = expanded && root.typedSsid === modelData.ssid ? root.typedPassword : "";
                                if (expanded && needsPassword) pwInput.forceActiveFocus();
                            }
                            readonly property bool needsPassword: modelData.secured && !modelData.known
                            // identifiant, certificat, WEP : formulaire dédié
                            readonly property bool needsForm: needsPassword && ["eap", "eap192", "wep"].includes(modelData.kind)
                            readonly property bool connecting: Services.Network.connectingSsid === modelData.ssid

                            width: netCol.width
                            height: expanded ? (needsPassword ? 100 : 72) : 44
                            radius: Services.Theme.radiusS
                            color: modelData.active ? Qt.tint(Services.Theme.surface, Qt.rgba(Services.Theme.popupAccent.r, Services.Theme.popupAccent.g, Services.Theme.popupAccent.b, 0.16)) : Services.Theme.surface
                            clip: true
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            opacity: 0
                            Timer { interval: Math.min(index, 10) * 30; running: true; onTriggered: netCard.opacity = 1; }
                            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                            Column {
                                anchors.fill: parent
                                anchors.margins: 10
                                anchors.leftMargin: 14; anchors.rightMargin: 14

                                Row {
                                    width: parent.width
                                    height: 24
                                    spacing: 8

                                    Text {
                                        text: modelData.secured ? "󰌾" : "󰌿"
                                        color: Services.Theme.textDim
                                        font.pixelSize: 13
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: modelData.ssid
                                        color: Services.Theme.text
                                        font.pixelSize: 13
                                        font.weight: (modelData.active) ? Font.Bold : Font.Medium
                                        anchors.verticalCenter: parent.verticalCenter
                                        // prend toute la place restante : les étiquettes et
                                        // la jauge de signal se calent à droite de la tuile
                                        width: parent.width - 21 - 18 - 8
                                               - (kindLbl.visible ? kindLbl.implicitWidth + 8 : 0)
                                               - (knownLbl.visible ? knownLbl.implicitWidth + 8 : 0)
                                               - (connLbl.visible ? connLbl.implicitWidth + 8 : 0)
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        id: kindLbl
                                        visible: text.length > 0
                                        text: ({ eap: "entreprise", eap192: "entreprise", wep: "WEP" })[modelData.kind] ?? ""
                                        color: modelData.kind === "wep" ? Services.Theme.warning : Services.Theme.textDim
                                        font.pixelSize: 11
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        id: knownLbl
                                        visible: modelData.known && !modelData.active
                                        text: "connu"
                                        color: Services.Theme.accent3
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        id: connLbl
                                        visible: netCard.connecting
                                        text: "connexion…"
                                        color: Services.Theme.popupAccent
                                        font.pixelSize: 11
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    // jauge signal visuelle, plus lisible qu'un chiffre seul
                                    Row {
                                        spacing: 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        Repeater {
                                            model: 4
                                            delegate: Rectangle {
                                                width: 3
                                                height: 5 + index * 3
                                                anchors.bottom: parent.bottom
                                                radius: 3
                                                color: (netCard.sig / 25) > index ? Services.Theme.popupAccent : Qt.rgba(1, 1, 1, 0.16)
                                            }
                                        }
                                    }
                                }

                                // zone dépliée : mot de passe ou actions rapides
                                Column {
                                    width: parent.width
                                    spacing: 6
                                    topPadding: 6
                                    visible: netCard.expanded

                                    Row {
                                        visible: netCard.needsPassword
                                        width: parent.width
                                        spacing: 6
                                        Rectangle {
                                            width: parent.width - 60; height: 26; radius: Services.Theme.radiusS
                                            color: Services.Theme.bgAlt
                                            TextInput {
                                                id: pwInput
                                                font.family: Services.Theme.fontFamily
                                                anchors.fill: parent
                                                anchors.margins: 6
                                                color: Services.Theme.text
                                                font.pixelSize: 12
                                                echoMode: TextInput.Password
                                                selectByMouse: true
                                                focus: netCard.expanded
                                                onTextEdited: { root.typedSsid = modelData.ssid; root.typedPassword = text; }
                                                onAccepted: root.submitPassword(modelData)
                                            }
                                        }
                                        Rectangle {
                                            width: 50; height: 26; radius: Services.Theme.radiusS
                                            color: Services.Theme.popupAccent
                                            opacity: root.passwordOk(modelData.kind, pwInput.text) ? 1 : 0.45
                                            Text { anchors.centerIn: parent; text: "OK"; font.pixelSize: 12; font.weight: Font.Bold; color: Services.Theme.bg }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.submitPassword(modelData)
                                            }
                                        }
                                    }

                                    Row {
                                        visible: !netCard.needsPassword
                                        spacing: 10
                                        Text {
                                            visible: !modelData.active
                                            text: "Se connecter"
                                            color: Services.Theme.popupAccent
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: { Services.Network.connectTo(modelData.ssid, ""); root.expandedSsid = ""; } }
                                        }
                                        Text {
                                            visible: modelData.known
                                            text: "Options"
                                            color: Services.Theme.text
                                            font.pixelSize: 12
                                            MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: root.openPage("options", modelData) }
                                        }
                                        Text {
                                            // entreprise : « Identifiants… » dans les options
                                            visible: modelData.known && ["psk", "sae", "wep"].includes(modelData.kind)
                                            text: "Mot de passe"
                                            color: Services.Theme.text
                                            font.pixelSize: 12
                                            MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: root.openPage("join", modelData) }
                                        }
                                        Text {
                                            visible: modelData.known
                                            text: "Oublier"
                                            color: Services.Theme.danger
                                            font.pixelSize: 12
                                            MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: { Services.Network.forgetNetwork(modelData.ssid); root.expandedSsid = ""; } }
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: netMouse
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                enabled: !netCard.expanded
                                onClicked: {
                                    if (netCard.needsForm) root.openPage("join", modelData);
                                    else root.expandedSsid = modelData.ssid;
                                }
                            }

                            // zone de fermeture (clic sur l'en-tête déjà déplié)
                            MouseArea {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 40
                                visible: netCard.expanded
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.expandedSsid = ""
                            }
                        }
                    }
                }

                ScrollBar.vertical: ScrollBar {
                    policy: netFlick.contentHeight > netFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                }
            }
        }

        Components.SoftButton {
            visible: root.listVisible
            width: parent.width; implicitHeight: 38
            icon: "󰐕"
            label: "Rejoindre un réseau masqué"
            onActivated: root.openPage("join", null)
        }
    }
}
