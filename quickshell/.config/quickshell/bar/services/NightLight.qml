pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mode nuit / filtre gamma via wlsunset (natif wlroots/Hyprland,
// préféré) ou gammastep en repli si wlsunset est absent. Détection
// automatique du binaire disponible au démarrage — aucun réglage
// manuel requis. Persisté dans Store.nightLightEnabled/Temperature.

Singleton {
    id: root

    property bool available: false
    property string binary: ""  // "wlsunset" | "gammastep" | ""
    property bool enabled: Store.nightLightEnabled ?? false
    // température en Kelvin : plus bas = plus chaud/orangé
    property int temperature: Store.nightLightTemperature ?? 4500

    Component.onCompleted: detectProc.running = true

    Process {
        id: detectProc
        command: ["sh", "-c", "command -v wlsunset >/dev/null 2>&1 && echo wlsunset || (command -v gammastep >/dev/null 2>&1 && echo gammastep || echo none)"]
        stdout: StdioCollector {
            onStreamFinished: {
                const bin = this.text.trim();
                root.binary = bin === "none" ? "" : bin;
                root.available = root.binary.length > 0;
                // n'applique pas ici : le binding réactif ci-dessous
                // s'en charge, y compris si Store.nightLightEnabled
                // n'avait pas encore fini de se charger depuis le
                // disque au moment de cette détection (chargement
                // asynchrone du fichier JSON — la vraie valeur peut
                // arriver après ce callback).
            }
        }
    }

    // S'applique dès que les deux conditions sont réunies (binaire
    // détecté ET enabled=true), peu importe l'ordre/timing dans lequel
    // elles arrivent — corrige le cas où Store.nightLightEnabled
    // finit de charger APRÈS la détection du binaire, ce qui faisait
    // que le filtre ne s'activait jamais tout seul au démarrage tant
    // qu'on n'ouvrait pas le popup pour re-déclencher manuellement.
    // Par applyDebounce : un seul lancement, même si setEnabled() le demande aussi.
    onAvailableChanged: if (available && enabled) applyDebounce.restart();
    onEnabledChanged: if (available) applyDebounce.restart();

    function toggle() {
        setEnabled(!root.enabled);
    }

    function setEnabled(v) {
        root.enabled = v;
        Store.nightLightEnabled = v;
        // toggle rapide (coché/décoché plusieurs fois de suite) : on
        // debounce pour n'appliquer que le dernier état voulu, au lieu
        // d'enchaîner des kill/start qui se chevauchent et laissent le
        // filtre dans un état incohérent avec la case cochée à l'écran.
        applyDebounce.restart();
    }

    function setTemperature(k) {
        const clamped = Math.max(2500, Math.min(6500, Math.round(k)));
        root.temperature = clamped;
        Store.nightLightTemperature = clamped;
        if (root.enabled) applyDebounce.restart();  // relance avec la nouvelle température
    }

    Timer {
        id: applyDebounce
        interval: 150
        onTriggered: { if (root.enabled) root._start(); else root._stop(); }
    }

    function _start() {
        if (root.binary === "wlsunset") {
            // wlsunset refuse -T == -t (température haute doit être
            // strictement supérieure à la basse). On simule un filtre
            // constant (piloté manuellement, pas de cycle jour/nuit)
            // en donnant un écart artificiel minimal de 1K entre les
            // deux, invisible à l'usage mais accepté par l'outil.
            // pkill puis un court délai avant relance : évite que la
            // nouvelle instance ne soit tuée par un pkill encore en
            // cours de traitement côté ancienne instance.
            const tLow = Math.min(6499, root.temperature);
            startProc.command = ["sh", "-c",
                `pkill -x wlsunset 2>/dev/null; sleep 0.15; wlsunset -T ${tLow + 1} -t ${tLow} >/dev/null 2>&1 &`];
        } else if (root.binary === "gammastep") {
            startProc.command = ["sh", "-c",
                `pkill -x gammastep 2>/dev/null; sleep 0.15; gammastep -O ${root.temperature} >/dev/null 2>&1 &`];
        } else {
            return;
        }
        startProc.running = true;
    }

    function _stop() {
        killProc.command = ["sh", "-c", `pkill -x ${root.binary} 2>/dev/null; true`];
        killProc.running = true;
    }

    Process { id: startProc; command: [] }
    Process { id: killProc; command: [] }
}
