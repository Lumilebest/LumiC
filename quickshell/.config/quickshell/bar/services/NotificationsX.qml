pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Hyprland

// Serveur de notifications freedesktop natif, partagé entre le
// toast/OSD flottant et l'onglet "Notifications" du menu central.

Singleton {
    id: root

    property NotificationServer server: NotificationServer {
        keepOnReload: true
        actionsSupported: true
        bodyMarkupSupported: false   // affiché en texte brut (ui/Text.qml)
        imageSupported: true

        onNotification: (notification) => root._receive(notification)
    }

    // Fenêtre pendant laquelle un message identique (même app, même titre,
    // même texte) est fusionné au lieu d'empiler un nouveau toast.
    readonly property int mergeWindowMs: 8000

    // Point d'entrée unique. Trois sources de doublons sont neutralisées :
    //  1. Rechargement du shell : avec keepOnReload, Quickshell RÉ-ÉMET
    //     toutes les notifs encore ouvertes (lastGeneration = true) à chaque
    //     reload (= chaque sauvegarde d'un fichier de config). Avant, chacune
    //     redevenait un nouveau toast + une nouvelle ligne d'historique
    //     -> la même notif affichée 2, 3, 4 fois. On la rattache maintenant
    //     à son entrée d'historique existante, sans toast.
    //  2. Remplacement (replaces_id) : l'app met à jour une notif existante
    //     (progression, lecteur média…) -> on met à jour l'entrée en place.
    //     Quickshell modifie alors l'objet natif SANS réémettre `notification` :
    //     c'est _bind() qui écoute ces changements (voir _applyUpdates).
    //  3. Rafale : l'app renvoie le même message plusieurs fois -> une seule
    //     entrée avec un compteur "×N".
    function _receive(notification) {
        notification.tracked = true;

        if (notification.lastGeneration) { root._adopt(notification); return; }

        // (2) même objet natif ou même id déjà présent dans cette session
        let entry = root.history.find(e => !e._persisted && (e._native === notification || (e.nid === notification.id && e._native !== null)));
        // (3) message identique très récent
        if (!entry) {
            const now = Date.now();
            entry = root.history.find(e => !e._persisted
                && now - e.timestamp < root.mergeWindowMs
                && e.appName === (notification.appName ?? "")
                && e.summary === (notification.summary ?? "")
                && e.body === (notification.body ?? ""));
            if (entry) entry.count = (entry.count ?? 1) + 1;
        }

        if (entry) {
            const old = entry._native;
            root._fill(entry, notification);
            root._bind(entry, notification);
            // ancienne notif native fusionnée : on la ferme côté DBus
            // (son handler `closed` l'ignore, elle n'est plus l'objet suivi)
            if (old && old !== notification) old.dismiss();
            root.history = [entry].concat(root.history.filter(e => e !== entry));
        } else {
            entry = { uid: root._nextUid(), count: 1, _persisted: false, _native: null };
            root._fill(entry, notification);
            root._bind(entry, notification);
            root._pushHistory(entry);
        }
        // (ré)affiche le toast en tête, minuteur relancé (timestamp neuf)
        root.liveToasts = [entry].concat(root.liveToasts.filter(e => e.uid !== entry.uid)).filter((e, i) => i < 5 || e.critical);
        root._persist();
    }

    // Ajoute en tête (50 max). Ce qui sort de l'historique est aussi fermé
    // côté DBus : sinon la notif restait en mémoire, image comprise.
    function _pushHistory(entry) {
        const all = [entry].concat(root.history);
        root.history = all.slice(0, 50);
        all.slice(50).forEach(e => root._closeNative(e));
    }

    // Notifs modifiées par leur app, regroupées : une mise à jour touche
    // souvent plusieurs champs, et certaines apps en envoient en rafale.
    property var _updated: []
    function _applyUpdates() {
        const todo = root._updated;
        root._updated = [];
        let changed = false;
        for (const u of todo) {
            if (u.entry._native !== u.n) continue;   // fermée ou remplacée entre-temps
            root._fill(u.entry, u.n);
            // même traitement qu'une notif reçue : toast réaffiché en tête
            root.liveToasts = [u.entry].concat(root.liveToasts.filter(e => e.uid !== u.entry.uid)).filter((e, i) => i < 5 || e.critical);
            root.history = [u.entry].concat(root.history.filter(e => e !== u.entry));
            changed = true;
        }
        if (changed) persistLater.restart();   // progression : pas une écriture par pour cent
    }
    Timer { id: persistLater; interval: 1000; onTriggered: root._persist() }

    // L'UI ne reçoit JAMAIS l'objet natif : on copie les champs affichables
    // dans une entrée JS plate. L'objet Notification peut être détruit à
    // tout moment (l'app le ferme côté DBus, expiration…) et un binding qui
    // lit encore `modelData.summary` sur un objet détruit fait crasher
    // Quickshell. La référence native n'est gardée que pour dismiss()/
    // actions, et elle est détachée dès que le signal `closed` arrive.
    function _fill(entry, n) {
        entry.nid = n.id;
        entry.summary = n.summary ?? "";
        entry.body = n.body ?? "";
        entry.appName = n.appName ?? "";
        entry.image = n.image ?? "";
        entry.timestamp = Date.now();
        entry.hasDefaultAction = (n.actions ?? []).some(a => a.identifier === "default");
        entry.critical = n.urgency === NotificationUrgency.Critical;
        const text = entry.summary + " " + entry.body;
        entry.code = root.extractCode(text);
        // parle d'un code sans qu'on ait su l'isoler (« R7KQ2 ») : pas sur le disque non plus
        entry.sensitive = root._codeHint.test(text) && /(?:^|[^\w-])(?=[A-Z-]*\d)[A-Z\d-]{4,}(?![\w-])/.test(text);
    }

    // --- Codes 2FA / de vérification (idée SwayNC) ---
    // Un code n'est retenu que si le texte parle de code / connexion /
    // vérification, pour ne pas proposer de copier une heure ou un montant.
    readonly property var _codeHint: /(code|otp|2fa|mfa|v[ée]rif|connexion|login|sign.?in|s[ée]curit|security|pin\b|authent|passcode|one.?time|usage unique)/i
    function extractCode(text) {
        const plain = text.replace(/<[^>]*>/g, " ");
        if (!root._codeHint.test(plain)) return "";
        const m = plain.match(/(?:^|[^\w-])(\d{3}[- ]\d{3}|\d{4,10}|[A-Z]{1,3}-\d{4,8})(?![\w-])/);
        // le tiret d'un préfixe (« G-123456 », « FB-12345 ») fait partie du code
        return m ? m[1].replace(/[- ]/g, /^[A-Z]/.test(m[1]) ? "-" : "") : "";
    }
    function copyCode(entry) {
        if (!entry?.code) return;
        // --sensitive : cliphist ignore cette copie, le code ne va pas sur le disque
        root._copyingUid = entry.uid;
        codeCopy.command = ["wl-copy", "--sensitive"];
        codeCopy.stdinEnabled = true;
        codeCopy.running = true;
        codeCopy.write(entry.code);
        codeCopy.stdinEnabled = false;
    }
    signal codeCopied(var uid, bool ok)
    property var _copyingUid: null
    Process {
        id: codeCopy
        command: []
        onExited: (code) => {
            if (code !== 0) console.warn("copie du code : wl-copy a échoué", code);
            root.codeCopied(root._copyingUid, code === 0);
        }
    }

    // --- Silence automatique (idée SwayNC : pas de toast pendant un partage
    // d'écran ni en plein écran / jeu). Les notifs critiques passent quand
    // même et tout reste dans l'historique. Désactivable (Store.autoQuiet).
    readonly property bool fullscreenActive: Hyprland.monitors.values.some(m => m.activeWorkspace?.hasFullscreen ?? false)
    readonly property string autoQuietReason: !Store.autoQuiet ? ""
        : Privacy.screen ? "partage d'écran"
        : fullscreenActive ? "plein écran"
        : GameMode.gameRunning ? "jeu en cours"
        : ""
    readonly property bool autoQuiet: autoQuietReason !== ""
    // toasts réellement affichés
    readonly property var visibleToasts: dndEnabled ? []
        : autoQuiet ? liveToasts.filter(e => e.critical)
        : liveToasts
    function _bind(entry, n) {
        entry._native = n;
        const updated = () => {
            if (entry._native !== n || root._updated.some(u => u.n === n)) return;
            root._updated.push({ entry, n });
            Qt.callLater(root._applyUpdates);
        };
        n.summaryChanged.connect(updated);
        n.bodyChanged.connect(updated);
        n.imageChanged.connect(updated);
        n.urgencyChanged.connect(updated);
        n.actionsChanged.connect(updated);
        n.closed.connect(() => {
            // seulement si c'est toujours l'objet suivi par cette entrée
            if (entry._native !== n) return;
            entry._native = null;
            // fermée par l'app (ou expirée) : plus rien à montrer en toast
            root.liveToasts = root.liveToasts.filter(e => e.uid !== entry.uid);
        });
    }

    // (1) notif ré-émise après un reload : rattachée à l'entrée persistée
    // correspondante (pour garder actions / fermeture DBus), jamais de toast.
    property var _pendingAdopt: []
    function _adopt(n) {
        if (!root._persistedLoaded) { root._pendingAdopt = root._pendingAdopt.concat([n]); return; }
        const same = e => e.summary === (n.summary ?? "") && e.body === (n.body ?? "") && e.appName === (n.appName ?? "");
        // nid absent (-1) = entrée enregistrée avant le suivi des id : on
        // se contente du contenu identique
        const entry = root.history.find(e => e._native === null && same(e) && (e.nid === n.id || (e.nid ?? -1) === -1));
        if (entry) {
            entry.hasDefaultAction = (n.actions ?? []).some(a => a.identifier === "default");
            root._bind(entry, n);
        } else if (root.history.some(e => e._native === n)) {
            return;
        } else if (root.history.length >= 50) {
            // plus de place : elle était déjà sortie de l'historique
            n.dismiss();
        } else {
            // absente de l'historique (ex. vidé entre-temps) : on l'y remet,
            // toujours sans toast
            const e = { uid: root._nextUid(), count: 1, _persisted: false, _native: null };
            root._fill(e, n);
            root._bind(e, n);
            root._pushHistory(e);
        }
    }
    function _loadHistoryOnce() {
        if (root._persistedLoaded) return;
        root._persistedLoaded = true;
        // les entrées live de cette session (déjà arrivées avant que Store
        // ait fini de charger) passent devant
        root.history = root.history.concat(root._loadPersisted()).slice(0, 50);
        const pending = root._pendingAdopt;
        root._pendingAdopt = [];
        pending.forEach(n => root._adopt(n));
        Qt.callLater(root._purgeCodes);
    }
    // Codes enregistrés par une ancienne version : retirés du fichier
    function _purgeCodes() {
        const saved = Store.notificationHistory || [];
        if (Store.ready && saved.some(n => n.code)) Store.notificationHistory = saved.filter(n => !n.code);
    }

    property var history: []
    // Notifications reçues durant CETTE session, pour les toasts
    // éphémères uniquement — jamais alimentée par l'historique
    // persisté rechargé au démarrage (voir _loadPersisted plus bas),
    // sinon de vieilles notifs d'une session précédente réapparaissent
    // comme toasts au lancement, restent "dismissed" côté visuel mais
    // gonflent quand même la hauteur de la fenêtre OSD tant que leur
    // Timer de retrait n'a pas fini de tourner.
    property var liveToasts: []

    // Identifiant stable par entrée : seul moyen fiable de retrouver une
    // entrée depuis l'UI, qui ne manipule que des copies.
    property int _uidCounter: 0
    function _nextUid() { return ++root._uidCounter; }
    function _resolve(entry) {
        if (!entry || entry.uid === undefined) return null;
        return root.liveToasts.find(e => e.uid === entry.uid)
            ?? root.history.find(e => e.uid === entry.uid)
            ?? null;
    }

    // Filet de sécurité : un toast ne peut jamais rester plus de 30 s (sauf
    // critique, qui attend un clic : voir ToastWindow.qml), quoi qu'il
    // arrive à son delegate (sinon la surface OSD reste mappée et mange les
    // clics en haut à droite).
    Timer {
        interval: 2000
        repeat: true
        running: root.liveToasts.length > 0
        onTriggered: {
            const now = Date.now();
            const kept = root.liveToasts.filter(e => e.critical || now - (e.timestamp ?? 0) < 30000);
            if (kept.length !== root.liveToasts.length) root.liveToasts = kept;
        }
    }
    property bool _persistedLoaded: false

    // L'objet Notification natif de Quickshell n'est pas sérialisable
    // (méthodes, connexions DBus vivantes) : on persiste une copie
    // plate des champs affichables uniquement. Au redémarrage, ces
    // entrées réapparaissent comme "historique" en lecture seule
    // (dismiss() les retire juste de la liste locale, sans DBus actif
    // derrière puisque la notification originale n'existe plus).
    function _loadPersisted() {
        return (Store.notificationHistory || []).filter(n => !n.code).map(n => ({
            uid: root._nextUid(),
            nid: n.nid ?? -1, count: n.count ?? 1,
            summary: n.summary, body: n.body, appName: n.appName,
            image: n.image ?? "", timestamp: n.timestamp,
            code: "", critical: false,
            hasDefaultAction: false,
            _persisted: true,
            _native: null
        }));
    }

    // Store se charge de façon asynchrone (FileView) : au moment de la
    // construction de ce singleton, Store.notificationHistory peut
    // encore être vide même si le fichier sur disque contient un
    // historique réel (la vraie valeur arrive après). Un simple
    // property initializer (comme avant) ne se ré-exécute jamais une
    // fois ce premier calcul fait, donc l'historique persisté ne se
    // chargeait quasiment jamais au démarrage. On réagit explicitement
    // au premier changement de Store.notificationHistory pour fusionner
    // l'historique persisté avec les notifications déjà reçues durant
    // cette session, sans dupliquer si Store change à nouveau plus tard
    // (rechargement du fichier depuis le disque, modifié en externe).
    Connections {
        target: Store
        function onNotificationHistoryChanged() { root._loadHistoryOnce(); }
    }
    // Filet de sécurité : si Store.notificationHistory ne "change"
    // jamais (fichier absent au premier lancement, ou timing du
    // FileView différent d'un système à l'autre — comportement déjà
    // documenté comme imprévisible ailleurs, voir NightLight.qml),
    // on tente quand même un chargement unique après un court délai,
    // pour ne jamais laisser l'historique persisté silencieusement
    // ignoré.
    Timer {
        interval: 500
        running: true
        onTriggered: root._loadHistoryOnce()
    }

    function _persist() {
        // les codes de vérification restent en mémoire, jamais sur le disque
        const flat = root.history.filter(n => !n.code && !n.sensitive).slice(0, 50).map(n => ({
            nid: n.nid ?? -1, count: n.count ?? 1,
            summary: n.summary ?? "", body: n.body ?? "",
            appName: n.appName ?? "", image: n.image ?? "",
            timestamp: n.timestamp ?? Date.now()
        }));
        Store.notificationHistory = flat;
    }

    // --- Ne pas déranger ---
    // Les notifications continuent d'arriver et d'être historisées ;
    // seul l'affichage du toast flottant (ToastWindow.qml) est masqué.
    property bool dndEnabled: false
    property real dndUntil: 0   // timestamp ms, 0 = indéfini (pas de minuteur)

    function setDnd(enabled, durationMinutes) {
        root.dndEnabled = enabled;
        root.dndUntil = (enabled && durationMinutes > 0) ? Date.now() + durationMinutes * 60000 : 0;
    }

    Timer {
        interval: 10000
        running: root.dndEnabled && root.dndUntil > 0
        repeat: true
        onTriggered: {
            if (root.dndUntil > 0 && Date.now() >= root.dndUntil) {
                root.dndEnabled = false;
                root.dndUntil = 0;
            }
        }
    }

    // Ferme côté DBus si l'objet natif existe encore. Appelé APRÈS
    // avoir retiré l'entrée des listes : dismiss() détruit l'objet.
    function _closeNative(entry) {
        const n = entry._native;
        entry._native = null;
        if (n) n.dismiss();
    }

    // Retire seulement le toast flottant (fin du minuteur) : la notif
    // reste dans l'historique du panneau central.
    function hideToast(entry) {
        if (!entry) return;
        liveToasts = liveToasts.filter(e => e.uid !== entry.uid);
    }

    function dismiss(entry) {
        // L'UI reçoit des COPIES (modelData d'un Repeater sur un tableau
        // JS = QVariantMap copié) : jamais de comparaison par identité,
        // toujours par uid, et on retrouve l'entrée réelle pour le DBus.
        entry = root._resolve(entry);
        // Garde anti double-dismiss (Toast + panneau)
        if (!entry) return;
        history = history.filter(e => e.uid !== entry.uid);
        liveToasts = liveToasts.filter(e => e.uid !== entry.uid);
        root._persist();
        _closeNative(entry);
    }

    // Clic sur un toast : déclenche l'action "default" de l'app
    // (ouvrir la conversation, le mail…) si elle en fournit une.
    function activate(entry) {
        entry = root._resolve(entry);
        if (!entry) return;
        const n = entry._native;
        const action = n ? (n.actions ?? []).find(a => a.identifier === "default") : null;
        if (!action) { dismiss(entry); return; }
        // invoke() ferme lui-même la notif (sauf si resident) : on
        // retire l'entrée et on lâche la référence native avant.
        entry._native = null;
        history = history.filter(e => e.uid !== entry.uid);
        liveToasts = liveToasts.filter(e => e.uid !== entry.uid);
        root._persist();
        action.invoke();
    }

    function clearAll() {
        const old = history.concat(liveToasts);
        history = [];
        liveToasts = [];
        root._persist();
        old.forEach(e => _closeNative(e));
    }
}
