import QtQuick
import qs.services as Services
import qs.components as Components
import qs.ui
// Réglages d'un réseau enregistré : connexion auto, adresse MAC,
// connexion limitée, DNS. Lus et écrits par scripts/wifi.sh.
Column {
    id: root
    property string ssid: ""
    property bool enterprise: false
    signal editCredentials()

    property bool autoconnect: true
    property string metered: "unknown"
    property string mac: ""
    readonly property bool loaded: Services.Network.options?.ssid === ssid

    function _load() {
        if (!loaded) return;
        const o = Services.Network.options;
        autoconnect = o.autoconnect !== "no";
        // « yes (guessed) » n'existe que pour l'état actif, pas pour un profil
        metered = o.metered || "unknown";
        mac = o.mac || "";
        dnsField.text = o.dns || "";
    }

    spacing: 10
    Component.onCompleted: Services.Network.loadOptions(ssid)
    Connections {
        target: Services.Network
        function onOptionsChanged() { root._load(); }
    }

    component Label: Text {
        color: Services.Theme.textDim
        font.pixelSize: 11; font.weight: Font.Bold
    }

    Text {
        visible: !root.loaded && !Services.Network.optionsMessage
        text: "Lecture des réglages…"
        color: Services.Theme.textDim; font.pixelSize: 12
    }

    Column {
        visible: root.loaded
        width: parent.width
        spacing: 10

        Components.ToggleTile {
            width: parent.width
            icon: "󰁪"
            label: "Connexion automatique"
            sub: root.autoconnect ? "Dès que le réseau est à portée" : "Seulement à la demande"
            on: root.autoconnect
            onToggled: root.autoconnect = !root.autoconnect
        }

        Label { text: "Adresse MAC" }
        Components.ChipRow {
            width: parent.width
            // une adresse fixée à la main dans le profil reste proposée
            model: [{ id: "", label: "Défaut" }, { id: "permanent", label: "Réelle" },
                    { id: "stable-ssid", label: "Par réseau" }, { id: "random", label: "Aléatoire" }]
                .concat(["", "permanent", "stable-ssid", "random"].includes(root.mac) ? [] : [{ id: root.mac, label: "Perso" }])
            current: root.mac
            onPicked: id => root.mac = id
        }

        Label { text: "Connexion limitée (partage 4G, forfait)" }
        Components.ChipRow {
            width: parent.width
            model: [{ id: "unknown", label: "Auto" }, { id: "yes", label: "Oui" }, { id: "no", label: "Non" }]
            current: root.metered
            onPicked: id => root.metered = id
        }

        Components.FormField {
            id: dnsField
            label: "Serveurs DNS"
            placeholder: "Automatique — ex. 1.1.1.1 9.9.9.9"
        }

        Row {
            width: parent.width
            spacing: 8
            Components.SoftButton {
                visible: root.enterprise
                width: (parent.width - 8) / 2; implicitHeight: 34
                label: "Identifiants…"
                onActivated: root.editCredentials()
            }
            Components.SoftButton {
                width: root.enterprise ? (parent.width - 8) / 2 : parent.width; implicitHeight: 34
                filled: true
                tone: Services.Theme.popupAccent
                label: Services.Network.optionsBusy ? "Application…" : "Appliquer"
                enabledBtn: !Services.Network.optionsBusy
                onActivated: Services.Network.saveOptions(root.ssid, {
                    autoconnect: root.autoconnect ? "yes" : "no",
                    metered: root.metered, mac: root.mac, dns: dnsField.text
                })
            }
        }
    }

    Text {
        visible: text.length > 0
        width: parent.width
        wrapMode: Text.Wrap
        text: Services.Network.optionsMessage
        color: Services.Network.optionsFailed ? Services.Theme.danger : Services.Theme.success
        font.pixelSize: 12
    }
}
