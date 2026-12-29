pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Règles créables librement par l'utilisateur, chacune avec :
//   - trigger  : "plug" (au branchement), "unplug" (au débranchement),
//                ou "threshold" (seuil de % franchi à la baisse, sur
//                batterie uniquement)
//   - action   : "profile" (changer de profil énergétique) ou "notify"
//                (envoyer une notification système)
//   - value    : le profil ciblé (si action="profile") et/ou un
//                message personnalisé (si action="notify")
//   - percent  : uniquement pour trigger="threshold"
//   - enabled  : activée ou non
//
// Règles évaluées DANS L'ORDRE DE LA LISTE, TOUTES INDÉPENDAMMENT (pas
// de "sinon-si" : une règle "plug" et une règle "threshold" peuvent
// toutes les deux se déclencher au même moment sans se bloquer l'une
// l'autre, puisque ce sont des déclencheurs différents). En revanche
// PLUSIEURS règles avec le MÊME trigger s'évaluent façon "sinon-si" :
// la première qui matche pour ce trigger l'emporte, les suivantes du
// même trigger sont ignorées. Réordonner change donc la priorité au
// sein d'un même trigger — utiliser moveRule(index, "up"|"down").
//
// Mode manuel : un changement de profil fait à la main (bouton dans le
// popup Énergie) active `manualOverride`, qui SUSPEND toutes les
// règles ci-dessus jusqu'à réactivation explicite.
//
// Persisté dans Store.batteryRulesV2 (nouveau format) et
// Store.batteryManualOverride.

Singleton {
    id: root

    // Surveillance directement dans le service, indépendante de tout
    // composant UI (bouton bar, popup) : les règles doivent s'appliquer
    // même si l'utilisateur n'a jamais ouvert le menu Énergie, tant que
    // le shell tourne. Auparavant ce Connections vivait dans
    // BatteryModule.qml (le bouton de la bar) — fonctionnellement
    // équivalent tant que ce module reste instancié, mais fragile
    // architecturalement : le service ne doit pas dépendre d'un
    // composant visuel pour fonctionner.
    Connections {
        target: BatteryX
        function onPercentageChanged() {
            root.checkRules(BatteryX.percentage, BatteryX.hasBattery, BatteryX.plugged, BatteryX.setProfile);
        }
        // `plugged` et non `charging` : une batterie pleine ne charge plus mais
        // reste branchée, elle déclenchait à tort les règles « débranché »
        function onPluggedChanged() {
            root.checkRules(BatteryX.percentage, BatteryX.hasBattery, BatteryX.plugged, BatteryX.setProfile);
        }
    }

    // État de départ mémorisé dès que la batterie est lue, et pas à son premier
    // changement : sinon un débranchement juste après le lancement était pris
    // pour l'état initial. UPower envoie l'état du secteur avant la batterie.
    readonly property bool batteryReady: (UPower.displayDevice?.ready ?? false) && BatteryX.hasBattery
    onBatteryReadyChanged: _initState()
    Component.onCompleted: _initState()
    function _initState() {
        if (batteryReady && !_initialized)
            root.checkRules(BatteryX.percentage, BatteryX.hasBattery, BatteryX.plugged, BatteryX.setProfile);
    }

    // règle: { trigger: "plug"|"unplug"|"threshold", percent: 30,
    //          action: "profile"|"notify", value: "power-saver"|<message>,
    //          enabled: true, continueChain: false }
    property var rules: Store.batteryRulesV2 || []
    property bool manualOverride: Store.batteryManualOverride || false

    function addRule(trigger, percent, action, value, notifyToo, notifyMessage, continueChain) {
        const r = rules.slice();
        r.push({
            trigger, percent: percent || 30, action, value: value || "",
            enabled: true,
            notifyToo: !!notifyToo,
            notifyMessage: notifyMessage || "",
            continueChain: !!continueChain
        });
        rules = r;
        Store.batteryRulesV2 = r;
    }

    function removeRule(index) {
        const r = rules.slice();
        r.splice(index, 1);
        rules = r;
        Store.batteryRulesV2 = r;
    }

    function toggleRule(index) {
        const r = rules.slice();
        r[index].enabled = !r[index].enabled;
        rules = r;
        Store.batteryRulesV2 = r;
    }

    // déplace une règle dans la liste : change sa priorité au sein des
    // règles partageant le même trigger (les précédentes gagnent)
    function moveRule(index, direction) {
        const target = direction === "up" ? index - 1 : index + 1;
        if (target < 0 || target >= rules.length) return;
        const r = rules.slice();
        [r[index], r[target]] = [r[target], r[index]];
        rules = r;
        Store.batteryRulesV2 = r;
    }

    function setManualOverride(enabled) {
        root.manualOverride = enabled;
        Store.batteryManualOverride = enabled;
    }

    // Appelé quand l'utilisateur change le profil À LA MAIN (bouton
    // dans le popup Énergie) : active le mode manuel, qui suspend
    // toutes les règles jusqu'à réactivation explicite.
    function notifyManualChange() {
        if (root.manualOverride) return;
        root.setManualOverride(true);
    }

    function triggerLabel(trigger) {
        if (trigger === "plug") return "Au branchement";
        if (trigger === "unplug") return "Au débranchement";
        return "Sous un seuil";
    }

    function actionLabel(action, value, percent, trigger) {
        const prefix = trigger === "threshold" ? "< " + percent + "% · " : "";
        if (action === "profile") {
            return prefix + "Profil → " + (value === "power-saver" ? "Éco" : value === "performance" ? "Perf" : "Équilibré");
        }
        if (action === "notify") return prefix + "Notification" + (value ? " : " + value : "");
        return prefix + action;
    }

    // libellé court affiché en badge quand une notification
    // additionnelle est activée sur une règle non-notify
    function notifyBadgeLabel(rule) {
        if (!rule.notifyToo || rule.action === "notify") return "";
        return rule.notifyMessage ? "+ notif : " + rule.notifyMessage : "+ notification";
    }

    // État courant exposé pour l'UI (mis à jour à chaque checkRules) —
    // permet d'indiquer quelle règle correspond à la situation actuelle
    // sans dépendre uniquement de l'historique de déclenchement.
    property bool currentlyCharging: false
    property real currentPercentage: 100

    // Une règle est "active" (en vigueur maintenant) si son
    // déclencheur correspond à l'état courant :
    //   - plug/unplug : correspond à l'état de charge actuel
    //   - threshold   : le niveau actuel est sous le seuil ET pas en charge
    // Ce n'est PAS "vient de se déclencher" mais "s'appliquerait si on
    // réévaluait maintenant" — utile pour un badge "en cours" persistant,
    // pas juste un flash au moment du déclenchement.
    function isRuleActive(rule) {
        if (!rule.enabled || root.manualOverride) return false;
        if (rule.trigger === "plug") return root.currentlyCharging;
        if (rule.trigger === "unplug") return !root.currentlyCharging;
        if (rule.trigger === "threshold") return !root.currentlyCharging && root.currentPercentage < rule.percent;
        return false;
    }

    // Surveillance : déclenchée par le binding BatteryX.percentage/charging
    // côté BatteryModule.qml (voir Connections là-bas), pas de polling séparé.
    property real _lastPercentage: 100
    property bool _lastCharging: false
    property bool _initialized: false

    function checkRules(percentage, hasBattery, charging, setProfileFn) {
        if (!hasBattery || !root.batteryReady) return;

        // état courant exposé à l'UI, mis à jour à chaque appel
        // (y compris le tout premier, contrairement à _lastPercentage)
        root.currentlyCharging = charging;
        root.currentPercentage = percentage;

        // premier appel : on mémorise l'état sans rien déclencher
        // (évite un faux "vient de brancher" au démarrage du shell)
        if (!root._initialized) {
            root._lastPercentage = percentage;
            root._lastCharging = charging;
            root._initialized = true;
            return;
        }

        if (root.manualOverride) {
            root._lastPercentage = percentage;
            root._lastCharging = charging;
            return;
        }

        const chargingChanged = charging !== root._lastCharging;
        const firedTriggers = {}; // { "plug": true, ... } — un seul déclenchement par trigger, façon sinon-si

        for (let i = 0; i < rules.length; i++) {
            const rule = rules[i];
            if (!rule.enabled) continue;
            if (firedTriggers[rule.trigger]) continue; // une règle de ce trigger a déjà matché ce cycle

            let matched = false;
            if (rule.trigger === "plug") {
                matched = chargingChanged && charging;
            } else if (rule.trigger === "unplug") {
                matched = chargingChanged && !charging;
            } else if (rule.trigger === "threshold") {
                if (charging) continue; // seuil pertinent uniquement sur batterie
                const t = rule.percent;
                const crossedDown = percentage < root._lastPercentage && root._lastPercentage >= t && percentage < t;
                const justUnpluggedBelow = chargingChanged && !charging && percentage < t;
                matched = crossedDown || justUnpluggedBelow;
            }

            if (matched) {
                root.fireRule(rule, setProfileFn);
                // continueChain=false (défaut) : comportement "sinon-si",
                // on bloque ce trigger pour le reste du cycle. continueChain
                // =true : on laisse les règles suivantes du même trigger
                // s'évaluer aussi, pour enchaîner plusieurs actions sans
                // dupliquer une règle ou déclencher une notif en double.
                if (!rule.continueChain) {
                    firedTriggers[rule.trigger] = true;
                }
            }
        }

        root._lastPercentage = percentage;
        root._lastCharging = charging;
    }

    function fireRule(rule, setProfileFn) {
        // action principale
        if (rule.action === "profile") {
            setProfileFn(rule.value);
        } else if (rule.action === "notify") {
            root.sendNotification(rule, rule.value);
        }

        // notification additionnelle, indépendante de l'action
        // principale — permet "Profil → Perf" ET une notif en même
        // temps, sans dupliquer la règle. On évite le doublon si
        // l'action principale est déjà une notification.
        if (rule.notifyToo && rule.action !== "notify") {
            root.sendNotification(rule, rule.notifyMessage);
        }
    }

    function sendNotification(rule, customMessage) {
        const body = customMessage || (rule.trigger === "plug" ? "Chargeur branché"
                   : rule.trigger === "unplug" ? "Chargeur débranché"
                   : "Batterie sous " + rule.percent + "%");
        // Process séparé par appel (pas de réutilisation d'un process
        // partagé) : si deux règles se déclenchent au même cycle, la
        // seconde commande n'écrase pas la première avant exécution.
        // On crée l'objet SANS running, on assigne command explicitement,
        // puis on lance — évite toute race où le process démarrerait
        // avant que le message soit réellement attaché à la commande.
        const proc = notifyComponent.createObject(root, {});
        if (!proc) {
            console.warn("BatteryRules: échec création process notification");
            return;
        }
        proc.command = ["notify-send", "-u", "critical", "--", "Batterie", body];
        proc.running = true;
    }

    Component {
        id: notifyComponent
        Process {
            command: []
            onExited: destroy()
        }
    }
}
