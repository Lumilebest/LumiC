pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Index des applications (via Quickshell.DesktopEntries, lecture native
// des .desktop — aucune dépendance externe, pas de rofi) + historique
// d'usage (le plus utilisé remonte en tête, persistant dans
// ~/.config/lumishell/store.json via Services.Store) + mini-calculatrice
// inline (tape "12*4+1" -> résultat affiché en tête de liste, Entrée
// copie dans le presse-papiers).
//
// Recherche : correspondance sur name / genericName / keywords,
// substring d'abord (rapide, prévisible), puis repli "sous-séquence"
// façon fuzzy-finder si rien ne matche en substring.

Singleton {
    id: root

    // {id: count} — nombre de lancements, persistant via Store.
    // Plafonné à maxUsageEntries et purgé des apps désinstallées à
    // chaque écriture : sans ça, la liste grossirait indéfiniment au
    // fil des installs/désinstalls d'apps sur la durée de vie du shell
    // (contrairement à Clipboard.entries, borné côté cliphist, ou à
    // notificationHistory, déjà tronqué ailleurs dans le projet).
    readonly property var usage: Store.launcherUsage ?? ({})
    readonly property int maxUsageEntries: 200

    function recordLaunch(id) {
        const known = new Set(DesktopEntries.applications.values.map(e => e.id));
        const u = {};
        // Ne garde que les apps encore installées.
        for (const key in root.usage) {
            if (known.has(key)) u[key] = root.usage[key];
        }
        u[id] = (u[id] ?? 0) + 1;

        const keys = Object.keys(u);
        if (keys.length > root.maxUsageEntries) {
            // Écarte les entrées les moins utilisées en premier.
            keys.sort((a, b) => u[a] - u[b]);
            for (const k of keys.slice(0, keys.length - root.maxUsageEntries)) delete u[k];
        }

        Store.launcherUsage = u;
    }

    function launch(entry) {
        if (!entry) return;
        root.recordLaunch(entry.id);
        // execute() ignore Terminal=true : btop, vim… ne s'ouvraient pas
        if (entry.runInTerminal)
            Quickshell.execDetached({ command: ["kitty", "-e", ...entry.command], workingDirectory: entry.workingDirectory });
        else entry.execute();
    }

    // Résultat calculatrice pour une requête, ou null si non applicable.
    // Autorise uniquement chiffres/opérateurs/parenthèses/point/espaces
    // -> aucune évaluation arbitraire de code.
    function calcResult(query) {
        const q = query.trim();
        if (!/^[0-9+\-*/().,\s%]+$/.test(q)) return null;
        if (!/[0-9]/.test(q)) return null;
        if (!/[+\-*/%]/.test(q)) return null; // évite d'afficher "42" tout seul comme un calcul
        try {
            const sanitized = q.replace(/,/g, ".");
            // eslint-disable-next-line no-new-func
            const value = Function(`"use strict"; return (${sanitized});`)();
            if (typeof value !== "number" || !isFinite(value)) return null;
            return Math.round(value * 1e10) / 1e10;
        } catch (e) {
            return null;
        }
    }

    function copyToClipboard(text) {
        copyProc.command = ["wl-copy"];
        copyProc.stdinEnabled = true;
        copyProc.running = true;
        copyProc.write(String(text));
        copyProc.stdinEnabled = false;
    }
    Process { id: copyProc; command: [] }

    // Toutes les apps visibles, triées par usage décroissant puis alpha.
    function allSorted() {
        const apps = DesktopEntries.applications.values.filter(e => !e.noDisplay);
        apps.sort((a, b) => {
            const ua = root.usage[a.id] ?? 0;
            const ub = root.usage[b.id] ?? 0;
            if (ub !== ua) return ub - ua;
            return a.name.localeCompare(b.name);
        });
        return apps;
    }

    function search(query) {
        const q = query.trim().toLowerCase();
        if (!q) return root.allSorted();

        const apps = DesktopEntries.applications.values.filter(e => !e.noDisplay);
        const substr = [];
        const fuzzy = [];

        for (const e of apps) {
            const name = (e.name ?? "").toLowerCase();
            const generic = (e.genericName ?? "").toLowerCase();
            const kw = (e.keywords ?? []).join(" ").toLowerCase();

            if (name.includes(q) || generic.includes(q) || kw.includes(q)) {
                substr.push(e);
                continue;
            }
            if (root._isSubsequence(q, name)) {
                fuzzy.push(e);
            }
        }

        const score = (e) => {
            const name = (e.name ?? "").toLowerCase();
            let s = 0;
            if (name === q) s += 1000;
            else if (name.startsWith(q)) s += 500;
            s += (root.usage[e.id] ?? 0) * 5;
            return s;
        };

        substr.sort((a, b) => score(b) - score(a));
        fuzzy.sort((a, b) => score(b) - score(a));
        return [...substr, ...fuzzy];
    }

    function _isSubsequence(needle, haystack) {
        let i = 0;
        for (let j = 0; j < haystack.length && i < needle.length; j++) {
            if (haystack[j] === needle[i]) i++;
        }
        return i === needle.length;
    }
}
