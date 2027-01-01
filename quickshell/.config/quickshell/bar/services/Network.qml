pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Networking

// Wi-Fi via l'API native Quickshell.Networking (NetworkManager par
// D-Bus) : états poussés en direct par NetworkManager, plus de sondage
// ni d'analyse de la sortie texte de nmcli. Bluetooth via l'API native
// Quickshell.Bluetooth. Débit et IP : lecture de /proc et `ip`.
// Entreprise (802.1X), réseaux masqués, WEP et réglages par réseau ne sont
// pas couverts par l'API native : ils passent par scripts/wifi.sh (nmcli).
// L'interface publique (propriétés / fonctions) est inchangée pour les
// modules qui l'utilisent (WifiModule, WifiPanel, SettingsModule).

Singleton {
    id: root

    // --- WiFi ---
    // Carte Wi-Fi connectée, sinon la première (null sur un PC sans Wi-Fi) :
    // avec une clé USB en plus de la carte interne, l'une des deux est inutilisée
    readonly property var _wifiDevices: Networking.devices.values.filter(d => d.type === DeviceType.Wifi)
    readonly property var wifiDevice: _wifiDevices.find(d => d.connected) ?? _wifiDevices[0] ?? null
    readonly property var activeNetwork: wifiDevice?.networks.values.find(n => n.connected) ?? null

    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property string currentSsid: activeNetwork?.name ?? ""
    readonly property int signalStrength: Math.round((activeNetwork?.signalStrength ?? 0) * 100)   // 0..100
    property string localIp: ""
    // [{ssid, signal, secured, kind, active, known, net}] — un seul point
    // d'accès par SSID (le plus fort), trié par signal décroissant
    readonly property var availableNetworks: {
        const best = new Map();
        for (const n of (wifiDevice?.networks.values ?? [])) {
            if (!n.name) continue;
            const e = {
                ssid: n.name,
                signal: Math.round(n.signalStrength * 100),
                secured: n.security !== WifiSecurityType.Open && n.security !== WifiSecurityType.Owe,
                kind: root.kindOf(n.security),
                active: n.connected,
                known: n.known,
                net: n
            };
            const prev = best.get(e.ssid);
            if (!prev || e.active || (!prev.active && e.signal > prev.signal)) best.set(e.ssid, e);
        }
        return [...best.values()].sort((a, b) => b.signal - a.signal);
    }
    // Famille de sécurité, telle qu'attendue par scripts/wifi.sh
    function kindOf(sec) {
        switch (sec) {
        case WifiSecurityType.Wpa3SuiteB192: return "eap192";
        case WifiSecurityType.Wpa2Eap:
        case WifiSecurityType.WpaEap: return "eap";
        case WifiSecurityType.StaticWep: return "wep";
        case WifiSecurityType.Sae: return "sae";
        case WifiSecurityType.Open:
        case WifiSecurityType.Owe: return "open";
        default: return "psk";
        }
    }
    // Connecté, mais bloqué derrière une page d'accueil (hôtel, gare, campus…)
    readonly property bool captivePortal: Networking.connectivity === NetworkConnectivity.Portal
    // Adresse en HTTP simple : c'est elle que le portail redirige vers sa page
    function openPortal() {
        Qt.openUrlExternally("http://neverssl.com/");
    }
    // Pas d'indicateur de scan dans l'API : la liste se remplit en direct
    // dès que le scanner est actif ; le spinner tourne les premières
    // secondes ou tant qu'aucun réseau n'est encore apparu.
    readonly property bool scanning: scanSpin.running || (!!wifiDevice?.scannerEnabled && availableNetworks.length === 0)
    property string connectError: ""    // message d'erreur affiché après un échec
    property string connectingSsid: ""  // réseau en cours de connexion (spinner)

    // --- Débit temps réel (interface active, wifi ou ethernet) ---
    property real downKBps: 0
    property real upKBps: 0
    property string activeInterface: ""
    // Type donné par NetworkManager. Interface qu'il ne liste pas (VPN, pont) :
    // c'est la carte derrière qui compte. Sans NetworkManager, repli sur le
    // nom : les interfaces Wi-Fi commencent par wl* (wlan0, wlp3s0...).
    readonly property bool isEthernetActive: {
        if (!activeInterface) return false;
        const devs = Networking.devices.values;
        const d = devs.find(x => x.name === activeInterface);
        if (d) return d.type === DeviceType.Wired;
        return devs.some(x => x.type === DeviceType.Wired && x.connected)
            || (!currentSsid && !activeInterface.startsWith("wl"));
    }
    property var _prevBytes: null  // {rx, tx, t}

    // --- Réseaux par câble USB (téléphone en partage de connexion, clé 4G,
    // adaptateur) ---
    // NetworkManager les voit comme des cartes filaires et s'y connecte seul.
    // scripts/usb-net.sh les reconnaît ; relancé quand une carte apparaît ou part.
    readonly property var _wired: Networking.devices.values.filter(d => d.type === DeviceType.Wired)
    readonly property string _wiredNames: _wired.map(d => d.name).sort().join(" ")
    property var _usbInfo: ({})      // { carte: { name, phone } }
    // [{iface, label, phone, connected, busy, hasLink, active}] ; active = porte la connexion
    readonly property var usbNetworks: _wired.filter(d => d.name in root._usbInfo).map(d => ({
        iface: d.name,
        label: root._usbInfo[d.name].name || (root._usbInfo[d.name].phone ? "Téléphone" : "Adaptateur USB"),
        phone: root._usbInfo[d.name].phone,
        connected: d.connected,
        busy: d.state === ConnectionState.Connecting || d.state === ConnectionState.Disconnecting || root.usbPending === d.name,
        hasLink: d.hasLink,
        active: d.name === root.activeInterface
    }))
    readonly property var activeUsb: usbNetworks.find(n => n.active) ?? null
    property string usbPending: ""
    property string usbError: ""

    on_WiredNamesChanged: { root.usbError = ""; usbScan.restart(); }
    // court délai : udev renomme la carte (usb0 -> enp…) juste après le branchement
    Timer { id: usbScan; interval: 300; running: true; onTriggered: { usbProc.running = false; usbProc.running = true; } }
    Process {
        id: usbProc
        command: ["bash", Quickshell.shellDir + "/scripts/usb-net.sh"]
        stdout: StdioCollector {
            onStreamFinished: { try { root._usbInfo = JSON.parse(this.text); } catch (e) {} }
        }
    }
    // nmcli : crée le profil s'il n'existe pas encore. Une carte déconnectée ici
    // le reste jusqu'au prochain branchement.
    function setUsbConnected(iface, on) {
        if (usbAction.running) return;
        root.usbError = "";
        root.usbPending = iface;
        usbAction.command = ["nmcli", "--wait", "30", "device", on ? "connect" : "disconnect", iface];
        usbAction.running = true;
    }
    Process {
        id: usbAction
        stderr: StdioCollector { id: usbErr }
        onExited: code => {
            root.usbPending = "";
            if (code !== 0) root.usbError = usbErr.text.trim().split("\n")[0] || "Connexion par USB impossible.";
        }
    }

    // Débit réseau : lecture directe de /proc/net/route (interface de la
    // route par défaut, métrique la plus basse) puis de /proc/net/dev
    // (compteurs d'octets) via FileView. Zéro fork : avant, un `sh` +
    // 2 `cat` toutes les 2 s, et `ip route` + `awk` tous les 5 ticks.
    // Limite : route par défaut IPv4 uniquement (comme `ip route` avant).
    property string _pendingIface: ""

    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: routeFile.reload()
    }

    FileView {
        id: routeFile
        path: "/proc/net/route"
        printErrors: false
        onLoaded: {
            // colonnes : Iface Destination Gateway Flags RefCnt Use Metric Mask ...
            let best = "", bestMetric = Infinity;
            for (const l of text().split("\n").slice(1)) {
                const p = l.trim().split(/\s+/);
                if (p.length < 8 || p[1] !== "00000000" || p[7] !== "00000000") continue;
                const metric = parseInt(p[6]);
                if (metric < bestMetric) { best = p[0]; bestMetric = metric; }
            }
            root._pendingIface = best;
            devFile.reload();
        }
    }

    FileView {
        id: devFile
        path: "/proc/net/dev"
        printErrors: false
        onLoaded: {
            const iface = root._pendingIface;
            let rx = NaN, tx = NaN;
            if (iface.length > 0) {
                for (const l of text().split("\n")) {
                    const i = l.indexOf(":");
                    if (i < 0 || l.slice(0, i).trim() !== iface) continue;
                    const f = l.slice(i + 1).trim().split(/\s+/);
                    rx = parseInt(f[0]);
                    tx = parseInt(f[8]);
                    break;
                }
            }
            if (isNaN(rx) || isNaN(tx)) {
                // pas de route par défaut (ou interface disparue)
                root.activeInterface = "";
                root.downKBps = 0;
                root.upKBps = 0;
                root._prevBytes = null;
                return;
            }
            const now = Date.now();
            root.activeInterface = iface;

            if (root._prevBytes && root._prevBytes.iface === iface) {
                const dt = (now - root._prevBytes.t) / 1000;
                if (dt > 0) {
                    root.downKBps = Math.max(0, (rx - root._prevBytes.rx) / 1024 / dt);
                    root.upKBps = Math.max(0, (tx - root._prevBytes.tx) / 1024 / dt);
                }
            }
            root._prevBytes = { iface, rx, tx, t: now };
        }
    }

    // IP locale : relue à chaque changement de connexion (Wi-Fi ou
    // filaire), plus un filet de sécurité lent (renouvellement DHCP).
    onActiveInterfaceChanged: _readIp()
    onCurrentSsidChanged: _readIp()
    function _readIp() {
        if (!activeInterface) { localIp = ""; return; }
        // seulement l'interface de la route par défaut (sinon docker0, VPN…)
        ipProc.command = ["ip", "-4", "-o", "addr", "show", "dev", activeInterface, "scope", "global"];
        ipProc.running = true;
    }
    Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root._readIp()
    }

    function formatRate(kbps) {
        if (kbps >= 1024) return (kbps / 1024).toFixed(1) + " Mo/s";
        return kbps.toFixed(0) + " Ko/s";
    }

    // Active le scanner (liste mise à jour en direct par NetworkManager)
    // puis le coupe après 30 s pour ne pas scanner en permanence.
    // NetworkManager répond de façon asynchrone : si la carte Wi-Fi n'est
    // pas encore connue (démarrage du shell), la demande est mémorisée et
    // appliquée dès son apparition.
    property bool _wantScan: false
    function scan() {
        root._wantScan = true;
        scanSpin.restart();
        scanStop.restart();
        root._applyScan();
    }
    function _applyScan() {
        for (const d of root._wifiDevices) {
            const on = root._wantScan && d === root.wifiDevice;
            if (d.scannerEnabled !== on) d.scannerEnabled = on;
        }
    }
    onWifiDeviceChanged: _applyScan()
    Timer { id: scanSpin; interval: 2500 }
    Timer {
        id: scanStop
        interval: 30000
        onTriggered: { root._wantScan = false; root._applyScan(); }
    }

    function _find(ssid) {
        return root.availableNetworks.find(n => n.ssid === ssid)?.net ?? null;
    }

    // Se connecte à un réseau : avec le mot de passe s'il est fourni,
    // sinon avec les identifiants déjà enregistrés par NetworkManager.
    // Le SSID (contrôlé par le point d'accès, donc potentiellement
    // hostile) ne passe plus par aucune commande : appel D-Bus direct.
    function connectTo(ssid, password) {
        const net = root._find(ssid);
        root.connectError = "";
        if (!net) {
            root.connectError = "Réseau " + ssid + " introuvable — actualisez la liste.";
            return;
        }
        root.connectingSsid = ssid;
        root._pending = net;
        if (password && password.length > 0) net.connectWithPsk(password);
        else net.connect();
    }

    // Réseau en cours de connexion : on suit son issue
    property var _pending: null
    Connections {
        target: root._pending
        function onConnectionFailed(reason) {
            const ssid = root.connectingSsid;
            root.connectingSsid = "";
            root._pending = null;
            root.connectError = reason === ConnectionFailReason.NoSecrets
                ? "Connexion à " + ssid + " impossible — mot de passe requis ou incorrect."
                : reason === ConnectionFailReason.WifiNetworkLost
                ? "Connexion à " + ssid + " impossible — réseau hors de portée."
                : reason === ConnectionFailReason.WifiAuthTimeout
                ? "Connexion à " + ssid + " impossible — délai d'authentification dépassé."
                : "Connexion à " + ssid + " impossible.";
        }
        function onConnectedChanged() {
            if (root._pending?.connected) {
                root.connectingSsid = "";
                root.connectError = "";
                root._pending = null;
            }
        }
    }
    // Filet de sécurité : jamais de spinner « Connexion… » éternel
    onConnectingSsidChanged: if (connectingSsid) connectTimeout.restart()
    Timer {
        id: connectTimeout
        interval: 45000
        onTriggered: if (root.connectingSsid) {
            root.connectError = "Connexion à " + root.connectingSsid + " impossible — délai dépassé.";
            root.connectingSsid = "";
            root._pending = null;
        }
    }

    // --- Réseaux particuliers et réglages (scripts/wifi.sh) ---
    readonly property string wifiScript: Quickshell.shellDir + "/scripts/wifi.sh"
    // Champs écrits sur stdin : les mots de passe ne passent pas en argument
    function _fields(o) {
        return Object.entries(o).map(([k, v]) => k + "=" + String(v).replace(/[\r\n]/g, "") + "\n").join("");
    }
    function joinAdvanced(fields) {
        if (joinProc.running) return;
        root.connectError = "";
        root._pending = null;
        root.connectingSsid = fields.ssid;
        joinProc.command = ["bash", root.wifiScript, "connect"];
        joinProc.stdinEnabled = true;
        joinProc.running = true;
        joinProc.write(root._fields(fields));
        joinProc.stdinEnabled = false;
    }
    Process {
        id: joinProc
        stderr: StdioCollector { id: joinErr }
        onExited: code => {
            root.connectingSsid = "";
            root.connectError = code === 0 ? "" : (joinErr.text.trim() || "Connexion impossible.");
        }
    }

    property var options: null          // {ssid, autoconnect, metered, mac, dns}
    property string optionsMessage: ""
    property bool optionsFailed: false
    readonly property bool optionsBusy: optSetProc.running
    function loadOptions(ssid) {
        root.options = null;
        root.optionsMessage = "";
        optGetProc.running = false;
        optGetProc.ssid = ssid;
        optGetProc.command = ["bash", root.wifiScript, "get", ssid];
        optGetProc.running = true;
    }
    function saveOptions(ssid, fields) {
        if (optSetProc.running) return;
        root.optionsMessage = "";
        optSetProc.command = ["bash", root.wifiScript, "set", ssid];
        optSetProc.stdinEnabled = true;
        optSetProc.running = true;
        optSetProc.write(root._fields(fields));
        optSetProc.stdinEnabled = false;
    }
    Process {
        id: optGetProc
        property string ssid: ""
        stdout: StdioCollector { id: optOut }
        stderr: StdioCollector { id: optGetErr }
        onExited: code => {
            if (code !== 0) {
                root.optionsFailed = true;
                root.optionsMessage = optGetErr.text.trim();
                return;
            }
            const o = { ssid: optGetProc.ssid };
            for (const l of optOut.text.split("\n")) {
                const i = l.indexOf("=");
                if (i > 0) o[l.slice(0, i)] = l.slice(i + 1);
            }
            root.options = o;
        }
    }
    Process {
        id: optSetProc
        stderr: StdioCollector { id: optSetErr }
        onExited: code => {
            root.optionsFailed = code !== 0;
            root.optionsMessage = code === 0 ? "Réglages appliqués." : (optSetErr.text.trim() || "Réglages refusés.");
        }
    }

    function forgetNetwork(ssid) {
        root._find(ssid)?.forget();
    }

    function disconnectCurrent() {
        root.activeNetwork?.disconnect();
    }

    function toggleWifi() {
        Networking.wifiEnabled = !Networking.wifiEnabled;
    }

    Process {
        id: ipProc
        // `ip -o` : une ligne par adresse, 4e champ = "192.168.1.23/24".
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                const first = this.text.trim().split("\n")[0] || "";
                root.localIp = (first.trim().split(/\s+/)[3] || "").split("/")[0];
            }
        }
    }

    // --- Bluetooth (API native) ---
    property var btAdapter: Bluetooth.defaultAdapter
    property bool btEnabled: btAdapter?.enabled ?? false
    property var btDevices: (btAdapter?.devices?.values ?? [])
        // appareils voisins sans nom (adresse seule) : du bruit pendant la recherche
        .filter(d => d.paired || !/^([0-9A-F]{2}[-:]){5}[0-9A-F]{2}$/i.test(d.name))

    function toggleBluetooth() {
        if (btAdapter) btAdapter.enabled = !btAdapter.enabled;
    }
    // Un appareil neuf est d'abord appairé, puis connecté. On suit l'issue
    // pour afficher « connexion… » et signaler les échecs.
    property var btPending: null
    property string btError: ""
    function connectBt(device) {
        if (root.btPending) return;
        root.btError = "";
        root.btPending = device;
        if (device.paired) {
            btTimeout.restart();
            device.connect();
        } else {
            // pas device.pair() : sans agent BlueZ, l'appairage est rejeté
            btPairProc.command = [Quickshell.shellDir + "/scripts/bt-pair.sh", device.address];
            btPairProc.running = true;
        }
    }
    Process {
        id: btPairProc
        stderr: StdioCollector { id: btPairErr }
        onExited: (code) => {
            if (code !== 0) root.btError = btPairErr.text.trim() || "Appairage impossible.";
            root.btPending = null;
        }
    }
    function _btFail() {
        if (!root.btPending || btPairProc.running) return;
        root.btError = "Connexion à " + root.btPending.name + " impossible. Vérifie qu'il est allumé, proche et sorti de son boîtier.";
        root.btPending = null;
    }
    Connections {
        target: root.btPending
        function onConnectedChanged() {
            if (!btPairProc.running && root.btPending?.connected) root.btPending = null;
        }
        function onStateChanged() { if (root.btPending?.state === BluetoothDeviceState.Disconnected) btSettle.restart(); }
    }
    Timer {
        id: btSettle
        interval: 1500
        onTriggered: {
            const d = root.btPending;
            if (d && !btPairProc.running && !d.connected && d.state !== BluetoothDeviceState.Connecting) root._btFail();
        }
    }
    Timer { id: btTimeout; interval: 30000; onTriggered: root._btFail() }
    function disconnectBt(device) {
        device.disconnect();
    }
    function forgetBt(device) {
        device.forget();
    }
    function toggleBtDiscovery() {
        if (!btAdapter) return;
        btAdapter.discovering = !btAdapter.discovering;
    }
    function stopBtDiscovery() {
        if (btAdapter?.discovering) btAdapter.discovering = false;
    }
    // la recherche vide la batterie et gêne les casques : 30 s suffisent
    Timer { running: root.btDiscovering; interval: 30000; onTriggered: root.stopBtDiscovery() }
    property bool btDiscovering: btAdapter?.discovering ?? false
}
