pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Météo via wttr.in, relue toutes les 30 min. Après un échec : nouvel essai
// au bout d'1 min, puis 2, 4, 8 et 16 min, et dès que le réseau revient.

Singleton {
    id: root
    property bool failed: false   // dernière requête météo échouée (réseau, curl, wttr.in)

    property string tempC: "--"
    property string feelsLikeC: "--"
    property string condition: ""
    property string humidity: "--"
    property string windKmph: "--"
    property string icon: "󰖐"
    // Code météo wttr.in (WWO) -> icône
    function iconFor(code, night) {
        const c = Number(code);
        if (c === 113) return night ? "󰖔" : "󰖙";
        if (c === 116) return night ? "󰼱" : "󰖕";
        if ([143, 248, 260].includes(c)) return "󰖑";
        if ([200, 386, 389, 392, 395].includes(c)) return "󰙾";
        if ([182, 185, 281, 284, 311, 314, 317, 320, 350, 362, 365, 374, 377].includes(c)) return "󰙿";
        if ([179, 227, 230, 323, 326, 329, 332, 335, 338, 368, 371].includes(c)) return "󰖘";
        if ([302, 305, 308, 356, 359].includes(c)) return "󰖖";
        if ([176, 263, 266, 293, 296, 299, 353].includes(c)) return "󰖗";
        return "󰖐";
    }
    // "08:42 AM" -> minutes depuis minuit
    function _min(t) {
        const m = String(t).match(/(\d+):(\d+) (AM|PM)/);
        return m ? (Number(m[1]) % 12 + (m[3] === "PM" ? 12 : 0)) * 60 + Number(m[2]) : NaN;
    }
    property var forecast: []      // [{day, min, max}] — 3 prochains jours
    property var hourly: []        // [{time, tempC, condition, icon}] — tranches de 3 h à venir (aujourd'hui puis les jours suivants)

    Timer {
        interval: 30 * 60 * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: proc.running = true
    }

    property int _tries: 0          // échecs de suite
    property bool _answered: false  // curl a rendu la main (faux s'il est absent)
    function _fail() { root.failed = true; root._tries++; }
    Timer {
        interval: 60000 * Math.pow(2, Math.max(0, Math.min(4, root._tries - 1)))
        running: root.failed
        repeat: true
        onTriggered: proc.running = true
    }
    Connections {
        target: Network
        function onActiveInterfaceChanged() { if (Network.activeInterface && root.failed) proc.running = true; }
    }

    Process {
        id: proc
        // binaire absent : aucun signal hormis celui-ci
        onRunningChanged: {
            if (running) root._answered = false;
            else if (!root._answered) root._fail();
        }
        command: ["curl", "-sf", "--max-time", "20", "https://wttr.in/?format=j1&lang=fr"]
        stdout: StdioCollector {
            onStreamFinished: {
                root._answered = true;
                try {
                    const data = JSON.parse(this.text);
                    const cur = data.current_condition[0];
                    root.tempC = cur.temp_C;
                    root.feelsLikeC = cur.FeelsLikeC;
                    root.condition = cur.lang_fr?.[0]?.value || cur.weatherDesc[0].value;
                    const astro = data.weather[0].astronomy?.[0] ?? {};
                    const rise = root._min(astro.sunrise) || 420, set = root._min(astro.sunset) || 1200;
                    const isNight = m => m < rise || m >= set;
                    const now = new Date();
                    root.icon = root.iconFor(cur.weatherCode, isNight(now.getHours() * 60 + now.getMinutes()));
                    root.humidity = cur.humidity;
                    root.windKmph = cur.windspeedKmph;
                    root.forecast = data.weather.slice(0, 3).map(d => ({
                        day: d.date,
                        min: d.mintempC,
                        max: d.maxtempC
                    }));
                    // tranches de 3 h ("0", "300"…) des 3 jours, en ne gardant
                    // que celles qui ne sont pas terminées
                    const slots = [];
                    data.weather.forEach((d, i) => {
                        for (const h of (d.hourly || [])) {
                            const hour = Math.floor(parseInt(h.time) / 100);
                            if (i * 24 + hour + 3 <= now.getHours()) continue;
                            slots.push({
                                time: hour,
                                tempC: h.tempC,
                                condition: h.lang_fr?.[0]?.value || h.weatherDesc[0].value,
                                icon: root.iconFor(h.weatherCode, isNight(hour * 60 + 90))
                            });
                        }
                    });
                    root.hourly = slots;
                    root.failed = false;
                    root._tries = 0;
                } catch (e) {
                    root._fail();
                    if (this.text.trim()) console.warn("météo :", e);
                }
            }
        }
    }
}
