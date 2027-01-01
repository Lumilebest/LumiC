pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Une seule horloge (3 s) pour toutes les métriques système. CPU / RAM /
// loadavg sont lus directement dans /proc (FileView, zéro fork) ; le reste
// passe par des Process ponctuels, lancés seulement si la donnée est
// affichée. Seuls nvidia-smi et intel_gpu_top tournent en flux continu.

Singleton {
    id: root

    // --- CPU ---
    property real cpuLoad: 0            // 0..1, moyenne glissante 1-3s
    property var cpuHistory: []         // dernières valeurs pour graph
    // --- Diagnostic : ce qui ne marche pas (affiché dans les panneaux) ---
    property bool warmedUp: false          // vrai 10 s après le lancement (évite les faux positifs au démarrage)
    property var toolsMissing: []          // outils absents du PATH (free, ps, df, btop…)
    property string raplState: ""          // "", "ok", "denied", "missing"
    property bool nvidiaFailed: false      // nvidia-smi présent mais ne répond pas
    property bool intelFailed: false       // intel_gpu_top présent mais sans droits / sans données
    function lacks(tool) { return root.toolsMissing.indexOf(tool) >= 0; }
    Timer { interval: 10000; running: true; onTriggered: root.warmedUp = true }
    Process {
        id: toolCheck
        running: true
        command: ["sh", "-c", "for t in free ps df lspci xdg-open btop wl-copy wl-paste cliphist nmcli brightnessctl curl awww pkexec cava; do command -v $t >/dev/null 2>&1 || echo $t; done"]
        stdout: StdioCollector {
            onStreamFinished: root.toolsMissing = this.text.trim().split("\n").filter(x => x.length > 0)
        }
    }

    property var svc: ({})                 // état des services : { NetworkManager: "active", … }
    function svcDown(name) { return root.svc[name] !== undefined && root.svc[name] !== "active"; }
    Process {
        id: svcCheck
        running: true
        command: ["sh", "-c",
            "for u in NetworkManager bluetooth power-profiles-daemon; do echo \"$u=$(systemctl is-active $u 2>/dev/null)\"; done; " +
            "echo \"cliphist-watch=$(pgrep -x wl-paste >/dev/null 2>&1 && echo active || echo inactive)\"; " +
            "echo \"awww-daemon=$(pgrep -x awww-daemon >/dev/null 2>&1 && echo active || echo inactive)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const o = {};
                for (const l of this.text.trim().split("\n")) {
                    const i = l.indexOf("=");
                    if (i > 0) o[l.slice(0, i)] = l.slice(i + 1).trim() || "inactive";
                }
                root.svc = o;
            }
        }
    }
    // Les bandeaux de diagnostic ne sont visibles que DANS les popups :
    // on re-vérifie à l'ouverture d'un menu (le bandeau disparaît donc
    // dès que le problème est corrigé) plutôt qu'en continu, avec un
    // filet de sécurité de 5 min. Évite ~6 processus toutes les 30 s.
    function recheckDiagnostics() {
        if (!toolCheck.running) toolCheck.running = true;
        if (!svcCheck.running) svcCheck.running = true;
    }
    Connections {
        target: PopupManager
        function onVisibleChanged() { if (PopupManager.visible && root.warmedUp) root.recheckDiagnostics(); }
    }
    Timer {
        interval: 300000
        running: true
        repeat: true
        onTriggered: root.recheckDiagnostics()
    }

    property real cpuPowerW: 0          // conso package CPU (RAPL), 0 = indisponible
    property real _raplPrevUj: -1
    property real _raplPrevMs: 0
    property var gpuHistory: []         // idem pour le GPU (alimenté par histTimer)
    property var ramHistory: []         // idem pour la RAM
    property real cpuTemp: 0            // °C
    property real cpuFreqGHz: 0         // fréquence moyenne des coeurs
    property string cpuModel: ""
    property var coreLoads: []          // charge 0..1 de chaque thread logique (cpu0..cpuN)
    property real cpuAvgBoot: 0         // charge moyenne depuis le démarrage de l'ordi (0..1)
    property real cpuAvg5min: 0         // charge moyenne sur les 5 dernières minutes (0..1)
    property real cpuAvg5minSpan: 0     // durée réellement couverte (s), < 300 juste après le lancement du shell
    property real cpuTempAvg: 0         // °C, moyenne des cœurs
    property real cpuTempMax: 0         // °C, cœur le plus chaud
    property string cpuTempMaxLabel: "" // ex. "Cœur 3"
    property var _cpuSamples: []        // [{ t, idle, total }] pour la moyenne glissante 5 min
    property var _prevCores: []
    property bool _hasCoreTemps: false

    // --- RAM ---
    property real ramUsedGB: 0
    property real ramTotalGB: 1
    property real ramLoad: 0            // 0..1
    property real ramAvailGB: 0         // mémoire réellement disponible (libre + cache récupérable)
    property real ramCacheGB: 0         // buffers + cache
    property real swapUsedGB: 0
    property real swapTotalGB: 0
    property var topMemProcesses: []    // [{name, memGB, pid}]

    // --- GPU : une seule carte surveillée à la fois pour ne pas
    // consommer de ressources inutilement (pas de polling en parallèle
    // sur iGPU + dGPU). Priorité : Nvidia dGPU > AMD dGPU > Intel iGPU.
    property string gpuVendor: ""       // GPU ACTIF : "nvidia" | "amd" | "intel" | ""
    property string gpuName: ""         // nom du GPU actif
    property var gpuAvailable: []       // [{vendor, name}] GPU utilisables détectés
    property real gpuLoad: 0
    property real gpuTemp: 0
    property int gpuClockMHz: 0
    property real gpuPowerW: 0
    property real vramUsedGB: 0
    property real vramTotalGB: 1
    property var gpuProcesses: []       // [{name, memGB}] (Nvidia uniquement, seule API dispo)

    // --- Top processes ---
    property var topProcesses: []       // [{name, cpu, pid}]
    property int coreCount: 1

    function killProcess(pid) {
        killProc.command = ["kill", "-TERM", String(pid)];
        killProc.running = true;
    }
    Process { id: killProc; command: []; onExited: topProc.running = true }

    Process {
        running: true
        command: ["sh", "-c", "grep -m1 'model name' /proc/cpuinfo | cut -d: -f2"]
        stdout: StdioCollector {
            onStreamFinished: root.cpuModel = this.text.trim().replace(/\(R\)|\(TM\)|CPU |Processor /g, "").replace(/\s+/g, " ")
        }
    }

    Process {
        id: coreCountProc
        running: true
        command: ["nproc"]
        stdout: StdioCollector {
            onStreamFinished: { const n = parseInt(this.text); if (!isNaN(n)) root.coreCount = n; }
        }
    }

    // --- Storage ---
    property var disks: []              // [{device, mount, usedGB, availGB, totalGB, effGB, fsType}]

    // Les popups signalent leur ouverture ici pour que les process
    // coûteux (liste des processus, détails GPU) ne tournent QUE quand
    // ils sont réellement affichés, au lieu de calculer en permanence
    // des données invisibles. Un module doit faire :
    //   Services.SystemStats.cpuPopupOpen = popup.visible
    property bool cpuPopupOpen: false
    // info-bulle CPU affichée : mesure aussi la fréquence (sinon "—")
    property bool cpuTipOpen: false
    onCpuTipOpenChanged: if (cpuTipOpen) freqProc.running = true
    property bool ramPopupOpen: false
    property bool gpuPopupOpen: false

    property var _prevCpu: null

    // Historique GPU / RAM pour les courbes des panneaux (40 points, 1 / 3 s)
    Timer {
        id: histTimer
        interval: 3000
        running: true
        repeat: true
        onTriggered: {
            root.ramHistory = root.ramHistory.concat([root.ramLoad]).slice(-40);
            if (root.gpuVendor.length > 0)
                root.gpuHistory = root.gpuHistory.concat([root.gpuLoad]).slice(-40);
        }
    }

    Timer {
        id: fastTimer
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            // CPU / RAM : lecture directe de /proc via FileView
            // (zéro fork ; avant : sh + grep + cat + ps + wc + awk + free).
            statFile.reload();
            memFile.reload();
            // fréquence et nb de processus : seulement si quelqu'un les affiche
            if (root.cpuPopupOpen || root.cpuTipOpen || Store.cpuDisplayMode === "freq") freqProc.running = true;
            if (root.cpuPopupOpen) procCountProc.running = true;
            // Nvidia / Intel : flux continu (voir nvidiaProc, intelProc),
            // inutile de le relancer (init NVML ~50 ms) à chaque tick.
            if (root.gpuVendor === "nvidia") {
                if (root.gpuPopupOpen) nvidiaProcList.running = true;
            }
            else if (root.gpuVendor === "amd" && root.amdHwmonPath) { amdProc.running = true; }
            if (root.cpuPopupOpen) { topProc.running = true; raplProc.running = true; }
            if (root.ramPopupOpen) topMemProc.running = true;
        }
    }

    // Température CPU : rythme adaptatif — plus la charge est haute,
    // plus on surveille souvent (~8 s si charge élevée, 15 s au repos).
    // Un CPU chaud dérive vite ; un CPU au repos change peu.
    // Panneau CPU ouvert : relevé toutes les 3s pour un affichage vivant.
    // La minuterie garde un intervalle fixe : le changer la relance, et une
    // charge oscillant autour de 60 % l'empêchait de jamais se déclencher.
    property real _tempLastMs: 0
    Timer {
        id: tempTimer
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const every = root.cpuPopupOpen ? 0 : (root.cpuLoad >= 0.6 ? 8000 : 15000);
            if (Date.now() - root._tempLastMs < every - 500) return;   // marge : la minuterie n'est pas exacte
            root._tempLastMs = Date.now();
            cpuTempProc.running = true; cpuCoreTempProc.running = true;
        }
    }

    // À l'ouverture du panneau CPU : relevés immédiats (température, liste
    // des processus). Le delta des processus a besoin de DEUX mesures : on
    // repart d'une base propre (sinon le delta couvrirait toute la période
    // où le panneau était fermé) puis on remesure 1s plus tard au lieu
    // d'attendre le prochain tick de 3s.
    // RAM / GPU : liste des processus dès l'ouverture du panneau
    // "/usr/lib/electron44/electron --type=gpu-process …" -> "electron · gpu-process"
    function prettyProcName(cmd) {
        const parts = String(cmd || "").trim().split(/\s+/);
        const base = (parts[0] || "?").split("/").pop();
        const type = parts.find(x => x.startsWith("--type="));
        return type ? base + " · " + type.slice(7) : base;
    }

    // --- Nom réel de l'application derrière un processus ---
    // `comm` est le nom du thread/processus tronqué à 15 caractères par le
    // noyau ("Isolated Web Co", "Main", "RDD Process" pour Firefox…).
    // On lit /proc/<pid>/exe (binaire réel) pour afficher "firefox", et
    // on garde comm en sous-titre. Cache par PID + comm (le noyau réutilise
    // les PID) : un seul petit fork par nouveau processus du top.
    property var _exeCache: ({})
    function _exeKey(p) { return p.pid + " " + p.name; }
    function _applyApps() {
        // binaire nommé par sa version ("2.1.329") : pas parlant -> on garde comm
        const appOf = (p) => { const e = root._exeCache[root._exeKey(p)] || ""; return /^[\d.]+$/.test(e) ? "" : e; };
        const f = (l) => l.map(p => Object.assign({}, p, { app: appOf(p) }));
        root.topProcesses = f(root.topProcesses);
        root.topMemProcesses = f(root.topMemProcesses);
    }
    function _resolveApps() {
        const todo = root.topProcesses.concat(root.topMemProcesses)
                         .filter(p => /^\d+$/.test(String(p.pid)) && !(root._exeKey(p) in root._exeCache));
        const pids = todo.map(p => String(p.pid));
        if (pids.length === 0 || exeProc.running) { root._applyApps(); return; }
        if (Object.keys(root._exeCache).length > 400) root._exeCache = ({});
        exeProc.keys = {};
        for (const p of todo) exeProc.keys[p.pid] = root._exeKey(p);
        exeProc.command = ["sh", "-c", "for p in " + pids.join(" ") +
            "; do e=$(readlink /proc/$p/exe 2>/dev/null); printf '%s\\t%s\\n' \"$p\" \"${e##*/}\"; done"];
        exeProc.running = true;
    }
    Process {
        id: exeProc
        property var keys: ({})   // pid -> clé du cache
        stdout: StdioCollector {
            onStreamFinished: {
                const c = root._exeCache;
                for (const l of this.text.split("\n")) {
                    const [pid, exe] = l.split("\t");
                    if (pid) c[exeProc.keys[pid]] = (exe || "").replace(/ \(deleted\)$/, "");
                }
                root._exeCache = c;
                root._applyApps();
            }
        }
    }

    onRamPopupOpenChanged: if (ramPopupOpen) topMemProc.running = true
    onGpuPopupOpenChanged: if (gpuPopupOpen && gpuVendor === "nvidia") nvidiaProcList.running = true

    onCpuPopupOpenChanged: {
        if (cpuPopupOpen) {
            root._prevProcCpu = ({});
            root._prevProcStat = null;
            root._raplPrevUj = -1;
            root.cpuPowerW = 0;
            raplProc.running = true;
            cpuTempProc.running = true;
            cpuCoreTempProc.running = true;
            topProc.running = true;
            freqProc.running = true;        // fréquence et nb de tâches tout de suite,
            procCountProc.running = true;   // sans attendre le prochain tick de 3 s
            topKick.restart();
        }
    }
    // Conso du CPU : le compteur RAPL cumule l'énergie en µJ ; la puissance
    // est la variation entre deux lectures divisée par le temps écoulé.
    // Le fichier est souvent réservé à root : lecture refusée => 0 (masqué).
    Process {
        id: raplProc
        command: ["sh", "-c", "f=/sys/class/powercap/intel-rapl:0/energy_uj; if [ -r $f ]; then cat $f; elif [ -e $f ]; then echo DENIED; else echo MISSING; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim();
                const uj = parseFloat(raw);
                if (isNaN(uj)) {
                    root.raplState = raw === "DENIED" ? "denied" : "missing";
                    root.cpuPowerW = 0;
                    return;
                }
                root.raplState = "ok";
                const now = Date.now();
                if (root._raplPrevUj >= 0 && uj >= root._raplPrevUj && now > root._raplPrevMs) {
                    const w = (uj - root._raplPrevUj) / 1000 / (now - root._raplPrevMs);
                    root.cpuPowerW = root.cpuPowerW > 0 ? root.cpuPowerW * 0.4 + w * 0.6 : w;
                }
                root._raplPrevUj = uj;
                root._raplPrevMs = now;
            }
        }
    }
    Timer {
        id: topKick
        interval: 1000
        onTriggered: if (root.cpuPopupOpen) topProc.running = true
    }

    // Températures par cœur via hwmon (coretemp Intel, k10temp/zenpower
    // AMD) : une ligne "driver|label|milli°C" par capteur. Sert à calculer
    // la moyenne des cœurs et le cœur le plus chaud ; si rien n'est lisible
    // on retombe sur la température unique de cpuTempProc.
    Process {
        id: cpuCoreTempProc
        // `read` (builtin du shell) au lieu de `cat` en sous-shell : ~30
        // processus évités à chaque relevé sur un CPU à 6 cœurs.
        command: ["sh", "-c",
            "for h in /sys/class/hwmon/hwmon*; do " +
            "  n=; { read -r n < \"$h/name\"; } 2>/dev/null; " +
            "  case \"$n\" in coretemp|k10temp|zenpower|cpu_thermal) " +
            "    for t in \"$h\"/temp*_input; do " +
            "      [ -r \"$t\" ] || continue; " +
            "      l=; { read -r l < \"${t%_input}_label\"; } 2>/dev/null; " +
            "      v=; { read -r v < \"$t\"; } 2>/dev/null; " +
            "      echo \"$n|$l|$v\"; " +
            "    done;; " +
            "  esac; " +
            "done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const entries = this.text.trim().split("\n").map(l => {
                    const p = l.split("|");
                    return { label: (p[1] || "").trim(), v: parseInt(p[2]) };
                }).filter(e => !isNaN(e.v) && e.v > 0);
                if (entries.length === 0) { root._hasCoreTemps = false; return; }

                // cœurs (Intel "Core N", AMD "Tccd N") ; à défaut tous les capteurs
                let cores = entries.filter(e => /^(core|tccd)/i.test(e.label));
                if (cores.length === 0) cores = entries;

                const sum = cores.reduce((a, e) => a + e.v, 0);
                const hot = cores.reduce((a, e) => e.v > a.v ? e : a, cores[0]);
                root.cpuTempAvg = sum / cores.length / 1000;
                root.cpuTempMax = hot.v / 1000;
                root.cpuTempMaxLabel = hot.label
                    .replace(/^core\s*/i, "Cœur ")
                    .replace(/^tccd\s*/i, "CCD ")
                    .replace(/^(tctl|tdie|package.*)$/i, "Package");
                // même source que le panneau : les Ryzen n'ont souvent pas de zone
                // thermique, cpuTempProc y lisait un autre capteur
                root.cpuTemp = root.cpuTempMax;
                root._hasCoreTemps = true;
            }
        }
    }

    Process {
        id: cpuTempProc
        // thermal_zone0 n'est pas garanti être le CPU (peut être WiFi,
        // batterie, chipset selon le matériel). On cherche dynamiquement
        // la zone dont le "type" correspond à un capteur CPU connu
        // (x86_pkg_temp = Intel package, coretemp, ou k10temp pour AMD).
        // `read` (builtin) plutôt que `cat` : aucun processus supplémentaire.
        command: ["sh", "-c",
            "for z in /sys/class/thermal/thermal_zone*; do " +
            "  t=; { read -r t < \"$z/type\"; } 2>/dev/null; " +
            "  case \"$t\" in x86_pkg_temp|coretemp|k10temp|cpu*|CPU*) v=0; { read -r v < \"$z/temp\"; } 2>/dev/null; echo \"$v\"; exit 0;; esac; " +
            "done; " +
            "v=0; { read -r v < /sys/class/thermal/thermal_zone0/temp; } 2>/dev/null; echo \"$v\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = parseInt(this.text);
                // pas de capteurs par cœur : moyenne = max = température unique
                if (!root._hasCoreTemps) {
                    if (!isNaN(v) && v > 0) root.cpuTemp = v / 1000;
                    root.cpuTempAvg = root.cpuTemp;
                    root.cpuTempMax = root.cpuTemp;
                    root.cpuTempMaxLabel = "";
                }
            }
        }
    }

    // Détection ponctuelle au démarrage : quel(s) GPU sont présents,
    // puis choix d'UN SEUL vendor à surveiller en priorité :
    // Nvidia dGPU > AMD dGPU > iGPU (Intel ou AMD) ; sur un portable
    // hybride, la puce intégrée d'abord (cf applyGpu). Utilise les vendor
    // ID PCI ([10de]=Nvidia, [1002]=AMD/ATI, [8086]=Intel) plutôt que
    // du matching de texte, qui peut se tromper sur des noms de
    // chipset ambigus ; cartes graphiques = classe PCI 03xx. On vérifie aussi la présence réelle des outils
    // nécessaires (nvidia-smi, intel_gpu_top) avant de les utiliser.
    Process {
        id: detectGpu
        command: ["sh", "-c", "lspci -nn 2>/dev/null | grep -E '\\[03[0-9a-f]{2}\\]:'; grep -qsx Battery /sys/class/power_supply/BAT*/type /sys/class/power_supply/CMB*/type && echo PORTABLE"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const cards = [];
                root._laptop = /^PORTABLE$/m.test(this.text);
                for (const line of this.text.split("\n")) {
                    let vendor = "";
                    if (/\[10de:/i.test(line)) vendor = "nvidia";
                    else if (/\[1002:/i.test(line)) vendor = "amd";
                    else if (/\[8086:/i.test(line)) vendor = "intel";
                    if (!vendor) continue;
                    // nom lisible : "TU104 [GeForce RTX 2070 SUPER]" -> "GeForce RTX 2070 SUPER"
                    let n = line.replace(/^\S+\s+[^:]*:\s*/, "").replace(/\s*\[[0-9a-f]{4}:[0-9a-f]{4}\].*$/i, "");
                    const br = n.match(/\[([^\]]+)\]\s*$/);
                    n = br ? br[1] : n.replace(/^(NVIDIA Corporation|Intel Corporation|Advanced Micro Devices, Inc\. \[AMD\/ATI\])\s*/, "");
                    if (!cards.some(c => c.vendor === vendor)) cards.push({ vendor, name: n });
                }
                root._gpuCards = cards;
                if (cards.some(c => c.vendor === "nvidia")) checkNvidiaTool.running = true;
                else root.applyGpu();
            }
        }
    }

    property var _gpuCards: []
    property bool _nvidiaOk: false
    property bool _laptop: false

    // Choisit le GPU surveillé : préférence utilisateur si dispo, sinon
    // priorité Nvidia > AMD > Intel. Un seul GPU est interrogé à la fois.
    // Portable hybride : l'inverse. nvidia-smi réveille la carte dédiée à
    // chaque lecture et l'empêche de s'éteindre, ce qui vide la batterie.
    function applyGpu() {
        const avail = root._gpuCards.filter(c => c.vendor !== "nvidia" || root._nvidiaOk);
        root.gpuAvailable = avail;
        const want = Store.gpuSelected;
        const pick = avail.find(c => c.vendor === want)
            || (root._laptop && avail.length > 1 && avail.find(c => c.vendor !== "nvidia"))
            || avail.find(c => c.vendor === "nvidia")
            || avail.find(c => c.vendor === "amd")
            || avail.find(c => c.vendor === "intel") || null;
        const v = pick ? pick.vendor : "";
        if (v !== root.gpuVendor) {
            root.gpuLoad = 0; root.gpuTemp = 0; root.gpuClockMHz = 0; root.gpuPowerW = 0;
            root.vramUsedGB = 0; root.vramTotalGB = 1; root.gpuProcesses = [];
        }
        root.gpuName = pick ? pick.name : "";
        root.gpuVendor = v;
    }

    Connections {
        target: Store
        function onGpuSelectedChanged() { root.applyGpu(); }
    }

    Process {
        id: checkNvidiaTool
        command: ["sh", "-c", "command -v nvidia-smi >/dev/null 2>&1 && echo yes || echo no"]
        stdout: StdioCollector {
            onStreamFinished: {
                root._nvidiaOk = (this.text.trim() === "yes");
                root.applyGpu();
            }
        }
    }

    Process {
        id: checkIntelTool
        running: root.gpuVendor === "intel"
        command: ["sh", "-c", "command -v intel_gpu_top >/dev/null 2>&1 && echo yes || echo no"]
        stdout: StdioCollector {
            onStreamFinished: root.hasIntelGpuTop = (this.text.trim() === "yes")
        }
    }
    property bool hasIntelGpuTop: false

    // Chemin sysfs du GPU AMD, résolu une fois si gpuVendor === "amd"
    property string amdHwmonPath: ""
    Process {
        id: findAmdHwmon
        running: root.gpuVendor === "amd"
        command: ["sh", "-c", // puce intégrée + carte dédiée : celle qui a le plus de mémoire
            "best=; max=-1; for c in /sys/class/drm/card[0-9]*/device; do [ -f \"$c/gpu_busy_percent\" ] || continue; v=0; { read -r v < \"$c/mem_info_vram_total\"; } 2>/dev/null; [ \"${v:-0}\" -gt \"$max\" ] && { max=$v; best=$c; }; done; echo \"$best\""]
        stdout: StdioCollector {
            onStreamFinished: root.amdHwmonPath = this.text.trim()
        }
    }

    property int processCount: 0

    // /proc/stat -> charge globale, par thread, moyennes boot / 5 min.
    // Les fichiers /proc ont une taille nulle : FileView les lit jusqu'à
    // EOF, reload() à chaque tick redonne une lecture fraîche.
    property real _lastStatMs: 0
    FileView {
        id: statFile
        path: "/proc/stat"
        printErrors: false
        onLoaded: {
            const nowMs = Date.now();
            if (nowMs - root._lastStatMs < 500) return;   // lecture initiale + 1er tick quasi simultanés
            root._lastStatMs = nowMs;

            const statLines = text().split("\n").filter(l => l.startsWith("cpu"));
            if (statLines.length < 1) return;

            const parseStat = l => {
                const p = l.trim().split(/\s+/).slice(1).map(Number);
                return { idle: p[3] + (p[4] || 0), total: p.reduce((a, b) => a + b, 0) };
            };
            const tot = parseStat(statLines[0]);
            const idle = tot.idle;
            const total = tot.total;

            // --- charge par thread logique ---
            const cores = statLines.slice(1).map(parseStat);
            if (root._prevCores.length === cores.length) {
                root.coreLoads = cores.map((c, i) => {
                    const dT = c.total - root._prevCores[i].total;
                    const dI = c.idle - root._prevCores[i].idle;
                    return dT > 0 ? Math.max(0, Math.min(1, 1 - dI / dT)) : 0;
                });
            }
            root._prevCores = cores;

            // --- moyenne depuis le démarrage : compteurs cumulés de /proc/stat ---
            if (total > 0) root.cpuAvgBoot = Math.max(0, Math.min(1, 1 - idle / total));

            // --- moyenne sur 5 min : on garde l'échantillon le plus
            // récent qui a au moins 5 min ; juste après le lancement du
            // shell on couvre moins (cpuAvg5minSpan le dit) ---
            const samples = root._cpuSamples.concat([{ t: nowMs, idle, total }]);
            while (samples.length > 2 && nowMs - samples[1].t >= 300000) samples.shift();
            root._cpuSamples = samples;
            const old = samples[0];
            if (total > old.total) {
                root.cpuAvg5min = Math.max(0, Math.min(1, 1 - (idle - old.idle) / (total - old.total)));
                root.cpuAvg5minSpan = (nowMs - old.t) / 1000;
            }

            if (root._prevCpu) {
                const dIdle = idle - root._prevCpu.idle;
                const dTotal = total - root._prevCpu.total;
                const load = dTotal > 0 ? 1 - (dIdle / dTotal) : 0;
                root.cpuLoad = Math.max(0, Math.min(1, load));
                const hist = root.cpuHistory.concat([root.cpuLoad]);
                root.cpuHistory = hist.slice(-40);
            }
            root._prevCpu = { idle, total };
        }
    }

    // Fréquence moyenne des cœurs : un seul awk (et seulement si affichée)
    Process {
        id: freqProc
        command: ["sh", "-c", "awk '{s+=$1;n++} END{if(n) print s/n; else print 0}' /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = parseFloat(this.text);
                if (!isNaN(f) && f > 0) root.cpuFreqGHz = f / 1000000;
            }
        }
    }

    // Nombre de processus (équivalent de `ps -e | wc -l`) : seulement
    // quand le panneau CPU est ouvert. Le glob ne liste que les
    // processus (pas les threads), sans aucun fork supplémentaire.
    Process {
        id: procCountProc
        command: ["sh", "-c", "set -- /proc/[0-9]*; echo $#"]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = parseInt(this.text);
                if (!isNaN(n)) root.processCount = n;
            }
        }
    }

    // /proc/meminfo -> RAM / swap. Mêmes définitions que procps-ng 4 :
    // used = total - available ; cache = buffers + cached + sreclaimable.
    FileView {
        id: memFile
        path: "/proc/meminfo"
        printErrors: false
        onLoaded: {
            const m = {};
            for (const l of text().split("\n")) {
                const i = l.indexOf(":");
                if (i > 0) m[l.slice(0, i)] = parseInt(l.slice(i + 1)) || 0;   // en kB
            }
            const GB = 1024 * 1024;   // kB -> GB
            const total = m.MemTotal || 0;
            if (total <= 0) return;
            const avail = m.MemAvailable ?? (m.MemFree || 0);
            const used = Math.max(0, total - avail);
            root.ramTotalGB = total / GB;
            root.ramUsedGB = used / GB;
            root.ramLoad = used / total;
            root.ramCacheGB = ((m.Buffers || 0) + (m.Cached || 0) + (m.SReclaimable || 0)) / GB;
            root.ramAvailGB = avail / GB;
            root.swapTotalGB = (m.SwapTotal || 0) / GB;
            root.swapUsedGB = Math.max(0, (m.SwapTotal || 0) - (m.SwapFree || 0)) / GB;
        }
    }

    Process {
        id: topMemProc
        command: ["sh", "-c", "ps -eo comm,pid,rss --sort=-rss --no-headers | head -4"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n").filter(l => l.length > 0);
                root.topMemProcesses = lines.map(l => {
                    const parts = l.trim().split(/\s+/);
                    const rssKb = parseInt(parts.pop());
                    const pid = parts.pop();
                    const name = parts.join(" ");
                    return { name, pid, memGB: rssKb / (1024 * 1024) };
                });
                root._resolveApps();
            }
        }
    }

    // nvidia-smi en flux continu (--loop-ms) : une seule initialisation
    // NVML au lieu d'une toutes les 3 s (~50 ms de CPU à chaque fois, et
    // un réveil du GPU). Une ligne CSV par échantillon, et --id=0 : sans lui, une par carte. Si le processus
    // meurt (rechargement du pilote...), nouvelle tentative après 10 s.
    property bool _nvHold: false
    Timer { id: nvRetry; interval: 10000; onTriggered: root._nvHold = false }
    Process {
        id: nvidiaProc
        running: root.gpuVendor === "nvidia" && !root._nvHold
        command: ["nvidia-smi", "--id=0", "--query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total,clocks.gr,power.draw", "--format=csv,noheader,nounits", "--loop-ms=3000"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                const p = line.split(",").map(s => parseFloat(s.trim()));
                if (p.length < 4 || isNaN(p[0])) { root.nvidiaFailed = true; return; }
                root.nvidiaFailed = false;
                root.gpuLoad = p[0] / 100;
                root.gpuTemp = p[1];
                root.vramUsedGB = p[2] / 1024;
                root.vramTotalGB = p[3] / 1024;
                if (!isNaN(p[4])) root.gpuClockMHz = Math.round(p[4]);
                if (!isNaN(p[5])) root.gpuPowerW = p[5];
            }
        }
        onExited: {
            if (root.gpuVendor === "nvidia") { root.nvidiaFailed = true; root._nvHold = true; nvRetry.restart(); }
        }
    }

    Process {
        id: nvidiaProcList
        command: ["sh", "-c", "nvidia-smi --query-compute-apps=process_name,used_memory --format=csv,noheader,nounits 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n").filter(l => l.length > 0);
                root.gpuProcesses = lines.map(l => {
                    const p = l.split(",").map(s => s.trim());
                    return { name: root.prettyProcName(p[0]), memGB: parseFloat(p[1]) / 1024 };
                });
            }
        }
    }

    // AMD : lecture directe des fichiers sysfs (gpu_busy_percent, temp,
    // mem_info_vram_used/total, fréquence, consommation), aucun outil
    // externe requis. Chaque fichier peut être absent selon le modèle ;
    // les valeurs manquantes retombent proprement à 0/masquées.
    Process {
        id: amdProc
        command: ["sh", "-c",
            `cat "${root.amdHwmonPath}/gpu_busy_percent" 2>/dev/null; echo ---; ` +
            `cat "${root.amdHwmonPath}/mem_info_vram_used" 2>/dev/null; echo ---; ` +
            `cat "${root.amdHwmonPath}/mem_info_vram_total" 2>/dev/null; echo ---; ` +
            `cat "${root.amdHwmonPath}"/hwmon/hwmon*/temp1_input 2>/dev/null; echo ---; ` +
            `cat "${root.amdHwmonPath}"/hwmon/hwmon*/freq1_input 2>/dev/null; echo ---; ` +
            // power1_input : seul présent sur les cartes récentes (RDNA3 et +)
            `cat "${root.amdHwmonPath}"/hwmon/hwmon*/power1_average 2>/dev/null || cat "${root.amdHwmonPath}"/hwmon/hwmon*/power1_input 2>/dev/null`]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("---").map(s => s.trim());
                if (parts.length < 3) return;
                root.gpuLoad = (parseFloat(parts[0]) || 0) / 100;
                root.vramUsedGB = (parseFloat(parts[1]) || 0) / (1024 ** 3);
                root.vramTotalGB = (parseFloat(parts[2]) || 1) / (1024 ** 3);
                if (parts[3]) root.gpuTemp = parseFloat(parts[3]) / 1000;
                if (parts[4]) root.gpuClockMHz = Math.round(parseFloat(parts[4]) / 1000000);
                if (parts[5]) root.gpuPowerW = parseFloat(parts[5]) / 1000000;
            }
        }
    }

    // Intel iGPU : pas de sysfs de charge standard sans intel_gpu_top
    // (nécessite root ou kernel.perf_event_paranoid=0). Flux continu, un
    // objet JSON toutes les 3 s : lancé à chaque relevé avec -n 1, il ne
    // mesurait que ~5 ms, son premier échantillon arrivant aussitôt.
    // Mêmes reprises que nvidiaProc s'il meurt.
    property bool _intelHold: false
    Timer { id: intelRetry; interval: 10000; onTriggered: root._intelHold = false }
    Process {
        id: intelProc
        running: root.gpuVendor === "intel" && root.hasIntelGpuTop && !root._intelHold
        command: ["intel_gpu_top", "-J", "-s", "3000"]
        stdout: SplitParser {
            // TABLEAU JSON : [ {...}, {...}, … ]. Seule l'accolade fermante
            // d'un échantillon est en début de ligne.
            splitMarker: "\n}"
            onRead: (chunk) => {
                const i = chunk.indexOf("{");
                if (i >= 0) root._readIntel(chunk.slice(i) + "}");
            }
        }
        onExited: {
            if (root.gpuVendor === "intel") { root.intelFailed = true; root._intelHold = true; intelRetry.restart(); }
        }
    }
    function _readIntel(raw) {
        try {
            const data = JSON.parse(raw);
            root.intelFailed = false;
            if ((data.period?.duration ?? 1000) < 100) return;   // premier échantillon : quelques ms, du bruit
            const engines = data.engines || {};
            const busyValues = Object.values(engines).map(e => {
                if (!e) return 0;
                // formats connus selon version d'intel_gpu_top :
                // busy: 12.34  |  busy: "12.34"  |  busy: {value: 12.34, unit: "%"}
                let b = e.busy ?? e["busy%"] ?? e.busy_pct;
                if (b && typeof b === "object") b = b.value ?? b.val;
                const n = parseFloat(b);
                return isNaN(n) ? 0 : n;
            });
            if (busyValues.length) root.gpuLoad = Math.min(1, Math.max(...busyValues) / 100);
        } catch (e) {
            // format inattendu : on garde la dernière valeur connue
            console.warn("intelProc parse failed:", e, "raw:", raw.slice(0, 600));
        }
    }

    property var _prevProcCpu: ({})  // { pid: cpuTicks }
    property var _prevProcStat: null // { idle, total } lus en même temps

    Process {
        id: topProc
        // Temps CPU cumulé (utime+stime, en ticks de 1/100 s) lu dans
        // /proc/<pid>/stat : 100x plus précis que `ps -o time` (secondes
        // entières, donc des pas de ~33% sur une fenêtre de 3s). Le nom
        // (comm) est entre parenthèses et peut contenir espaces et
        // parenthèses : on isole donc la DERNIÈRE ")" avant de découper.
        // Une ligne par processus : "pid<TAB>nom<TAB>ticks", après celle du
        // processeur entier : "cpu<TAB>inactif<TAB>total".
        command: ["sh", "-c",
            "awk 'FILENAME==\"/proc/stat\" { if(FNR==1) printf \"cpu\\t%d\\t%d\\n\", $5+$6, $2+$3+$4+$5+$6+$7+$8+$9; next } " +
            "{ i=index($0,\"(\"); j=0; " +
            "for(k=length($0);k>i;k--) if(substr($0,k,1)==\")\"){j=k;break}; " +
            "if(!j) next; n=split(substr($0,j+2),a,\" \"); " +
            "printf \"%s\\t%s\\t%d\\n\", substr($0,1,i-2), substr($0,i+1,j-i-1), a[12]+a[13] }' " +
            "/proc/stat /proc/[0-9]*/stat 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n").filter(l => l.length > 0);
                const now = Date.now() / 1000;
                const prev = root._prevProcCpu || {};
                const nextPrev = {};
                const candidates = [];
                const TICKS_PER_SEC = 100; // CLK_TCK, 100 sur Linux x86/ARM

                // CPU réellement occupé en ce moment, en "cœurs équivalents"
                // (charge globale x nb de threads). Sert de référence 100% :
                // la part d'un processus = ce qu'il consomme / ce que le CPU
                // consomme au total, pas / la capacité maximale de la machine.
                // Mesuré sur la même durée que les processus : cpuLoad a jusqu'à
                // 3 s de retard, et donnait 100 % à chacun quand la charge montait.
                const head = (lines[0] ?? "").split("\t");
                const stat = head[0] === "cpu" ? { idle: Number(head[1]), total: Number(head[2]) } : null;
                if (stat) lines.shift();
                const ps = root._prevProcStat;
                const load = stat && ps && stat.total > ps.total
                    ? 1 - (stat.idle - ps.idle) / (stat.total - ps.total) : root.cpuLoad;
                root._prevProcStat = stat;
                const busyCores = Math.max(load * root.coreCount, 0.02);

                for (const l of lines) {
                    const parts = l.split("\t");
                    if (parts.length < 3) continue;
                    const pid = parts[0];
                    const name = parts[1];
                    const ticks = parseInt(parts[2]);
                    if (isNaN(ticks)) continue;

                    nextPrev[pid] = { ticks, t: now };
                    // un processus absent du relevé précédent n'a pas de
                    // delta (évite un pic artificiel à sa première mesure)
                    const prevEntry = prev[pid];
                    if (!prevEntry) continue;

                    const dt = now - prevEntry.t;
                    const dTicks = ticks - prevEntry.ticks;
                    if (dt > 0 && dTicks > 0) {
                        const cores = dTicks / TICKS_PER_SEC / dt;   // cœurs équivalents utilisés
                        candidates.push({
                            name, pid,
                            cpu: cores * 100,                         // % d'UN cœur (comme top)
                            share: Math.min(100, cores / busyCores * 100) // % de la charge CPU actuelle
                        });
                    }
                }

                root._prevProcCpu = nextPrev;
                candidates.sort((a, b) => b.cpu - a.cpu);
                root.topProcesses = candidates.slice(0, 4);
                root._resolveApps();
            }
        }
    }

    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: diskProc.running = true
    }

    Process {
        id: diskProc
        command: ["sh", "-c", "df -B1 -x tmpfs -x devtmpfs -x squashfs -x overlay --output=source,target,used,avail,size,fstype | tail -n +2"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n").filter(l => l.length > 0);
                const seen = {};
                const out = [];
                for (const l of lines) {
                    const p = l.trim().split(/\s+/);
                    if (p.length < 6) continue;
                    const n = p.length;
                    const src = p[0];
                    const zfs = p[n - 1] === "zfs";   // source = « pool/jeu/de/données », pas /dev/…
                    if (!zfs && (!src.startsWith("/dev/") || src.startsWith("/dev/loop") || src.startsWith("/dev/zram"))) continue;
                    const key = zfs ? "zfs:" + src.split("/")[0] : src;
                    const mount = p.slice(1, n - 4).join(" ");
                    const used = parseInt(p[n - 4]) / (1024 ** 3);
                    const avail = parseInt(p[n - 3]) / (1024 ** 3);
                    const total = parseInt(p[n - 2]) / (1024 ** 3);
                    const d = {
                        device: src, mount: mount,
                        usedGB: used, availGB: avail, totalGB: total,
                        effGB: used + avail,   // taille effective (hors blocs réservés)
                        fsType: p[n - 1]
                    };
                    // dédoublonne (sous-volumes btrfs, bind mounts) : garde le montage le plus court
                    if (seen[key] !== undefined) {
                        if (mount.length < out[seen[key]].mount.length) out[seen[key]] = d;
                        continue;
                    }
                    seen[key] = out.length;
                    out.push(d);
                }
                out.sort((a, b) => a.mount === "/" ? -1 : b.mount === "/" ? 1 : a.mount.localeCompare(b.mount));
                root.disks = out;
            }
        }
    }
}
