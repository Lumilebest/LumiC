import QtQuick
import qs.services as Services
import qs.components as Components
import qs.ui
// Connexion à un réseau « particulier » : entreprise (802.1X, eduroam),
// WEP, ou réseau masqué saisi à la main (ssid vide).
Column {
    id: root
    property string ssid: ""           // vide = réseau masqué, tout est à saisir
    property string kind: "psk"        // sécurité détectée (voir Network.kindOf)
    property bool replace: false       // nouveaux identifiants d'un réseau connu
    signal done()

    readonly property bool manual: ssid.length === 0
    readonly property bool enterprise: kind === "eap" || kind === "eap192"
    property string eap: kind === "eap192" ? "tls" : "peap"
    property string phase2: "mschapv2"
    property string ca: "system"
    readonly property bool tls: eap === "tls"

    readonly property bool ready: {
        if (manual && ssidField.text.length === 0) return false;
        if (kind === "open") return true;
        if (kind === "psk") return pskValid(secretField.text);
        if (!enterprise) return secretField.text.length > 0;
        if (identityField.text.length === 0) return false;
        if (ca === "file" && caField.text.length === 0) return false;
        if (ca === "system" && domainField.text.length === 0) return false;   // refusé aussi par wifi.sh
        return tls ? certField.text.length > 0 && keyField.text.length > 0 : secretField.text.length > 0;
    }

    // WPA : 8 à 63 caractères, ou la clé brute de 64 chiffres hexadécimaux
    function pskValid(s) { return (s.length >= 8 && s.length <= 63) || /^[0-9a-f]{64}$/i.test(s); }

    // Le formulaire reste ouvert jusqu'au résultat : en cas d'échec, rien
    // n'est à ressaisir
    property bool submitted: false
    Connections {
        target: Services.Network
        function onConnectingSsidChanged() {
            if (!root.submitted || Services.Network.connectingSsid) return;
            root.submitted = false;
            // connectError est écrit juste après connectingSsid
            Qt.callLater(root._finish);
        }
    }
    function _finish() { if (!Services.Network.connectError) done(); }

    function submit() {
        if (!ready || Services.Network.connectingSsid) return;
        Services.Network.joinAdvanced({
            ssid: manual ? ssidField.text : ssid,
            hidden: manual ? "yes" : "no",
            security: kind,
            secret: kind === "open" ? "" : secretField.text,
            eap: eap, phase2: phase2,
            identity: identityField.text, anonymous: anonField.text,
            ca: ca, cafile: caField.text, domain: domainField.text,
            cert: certField.text, key: keyField.text,
            replace: replace ? "yes" : "no"
        });
        submitted = Services.Network.connectingSsid.length > 0;
    }

    spacing: 10
    Component.onCompleted: (manual ? ssidField : enterprise ? identityField : secretField).focusField()

    component Label: Text {
        color: Services.Theme.textDim
        font.pixelSize: 11; font.weight: Font.Bold
    }

    Components.FormField {
        id: ssidField
        visible: root.manual
        label: "Nom du réseau (SSID)"
        placeholder: "Exactement comme diffusé, majuscules comprises"
        onAccepted: root.submit()
    }
    Label { visible: root.manual; text: "Sécurité" }
    Components.ChipRow {
        visible: root.manual
        width: parent.width
        model: [
            { id: "open", label: "Ouvert" }, { id: "psk", label: "WPA" }, { id: "sae", label: "WPA3" },
            { id: "eap", label: "Entrepr." }, { id: "wep", label: "WEP" }
        ]
        current: root.kind
        onPicked: id => root.kind = id
    }

    // --- Entreprise (802.1X) ---
    Label { visible: root.enterprise; text: "Méthode d'authentification" }
    Components.ChipRow {
        visible: root.enterprise && root.kind !== "eap192"   // 192 bits : TLS imposé
        width: parent.width
        model: [{ id: "peap", label: "PEAP" }, { id: "ttls", label: "TTLS" }, { id: "tls", label: "Certificat" }]
        current: root.eap
        onPicked: id => { root.eap = id; root.phase2 = id === "ttls" ? "pap" : "mschapv2"; }
    }
    Components.ChipRow {
        visible: root.enterprise && !root.tls
        width: parent.width
        model: root.eap === "ttls"
            ? [{ id: "pap", label: "PAP" }, { id: "mschapv2", label: "MSCHAPv2" }]
            : [{ id: "mschapv2", label: "MSCHAPv2" }, { id: "gtc", label: "GTC" }]
        current: root.phase2
        onPicked: id => root.phase2 = id
    }
    Components.FormField {
        id: identityField
        visible: root.enterprise
        label: "Identifiant"
        placeholder: "ex. prenom.nom@universite.fr"
        onAccepted: root.submit()
    }
    Components.FormField {
        id: certField
        visible: root.enterprise && root.tls
        label: "Certificat client"
        placeholder: "~/certificats/client.pem"
        onAccepted: root.submit()
    }
    Components.FormField {
        id: keyField
        visible: root.enterprise && root.tls
        label: "Clé privée"
        placeholder: "~/certificats/client.key"
        onAccepted: root.submit()
    }
    Components.FormField {
        id: secretField
        visible: root.kind !== "open"
        secret: true
        label: root.enterprise && root.tls ? "Mot de passe de la clé (si chiffrée)" : "Mot de passe"
        onAccepted: root.submit()
    }
    Components.FormField {
        id: anonField
        visible: root.enterprise && !root.tls
        label: "Identité anonyme (facultatif)"
        placeholder: "ex. anonymous@universite.fr"
        onAccepted: root.submit()
    }

    Label { visible: root.enterprise; text: "Vérification du serveur" }
    Components.ChipRow {
        visible: root.enterprise
        width: parent.width
        model: [{ id: "system", label: "Système" }, { id: "file", label: "Fichier" }, { id: "none", label: "Aucune" }]
        current: root.ca
        onPicked: id => root.ca = id
    }
    Components.FormField {
        id: caField
        visible: root.enterprise && root.ca === "file"
        label: "Certificat d'autorité (CA)"
        placeholder: "~/certificats/ca.pem"
        onAccepted: root.submit()
    }
    Components.FormField {
        id: domainField
        visible: root.enterprise && root.ca !== "none"
        label: "Domaine du serveur " + (root.ca === "system" ? "(obligatoire)" : "(recommandé)")
        placeholder: "ex. universite.fr"
        onAccepted: root.submit()
    }
    Text {
        visible: text.length > 0
        width: parent.width
        wrapMode: Text.Wrap
        color: Services.Theme.warning
        font.pixelSize: 11
        text: root.kind === "wep" ? "Le WEP se casse en quelques minutes : ce réseau n'est pas confidentiel."
            : !root.enterprise ? ""
            : root.ca === "none" ? "Sans vérification, un faux point d'accès du même nom peut récupérer vos identifiants."
            : root.ca === "system" && domainField.text.length === 0 ? "Indiquez le domaine : sans lui, le certificat de n'importe quel serveur public serait accepté."
            : ""
    }

    Components.SoftButton {
        width: parent.width; implicitHeight: 34
        filled: true
        tone: Services.Theme.popupAccent
        label: root.submitted ? "Connexion…" : "Se connecter"
        enabledBtn: root.ready && !Services.Network.connectingSsid
        onActivated: root.submit()
    }
}
