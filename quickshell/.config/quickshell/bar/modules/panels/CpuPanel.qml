import QtQuick
import qs.components as Components
import qs.services as Services
import qs.ui
Item {
    id: root
    implicitHeight: col.implicitHeight

    function loadColor(v) {
        return v >= 0.85 ? Services.Theme.danger : v >= 0.6 ? Services.Theme.warning : Services.Theme.popupAccent;
    }
    function tempColor(t) {
        return t >= 85 ? Services.Theme.danger : t >= 70 ? Services.Theme.warning : Services.Theme.popupAccent;
    }
    function tempText(t) { return t > 0 ? t.toFixed(0) + "°C" : "--"; }
    function pct(v) { return Math.round(v * 100) + "%"; }
    // durée réellement couverte par la moyenne glissante (moins de 5 min
    // juste après le lancement du shell)
    function spanLabel(sec) {
        if (sec >= 290) return "5 dernières min";
        if (sec < 60) return "Dernières " + Math.max(1, Math.round(sec)) + " s";
        return "Dernières " + Math.round(sec / 60) + " min";
    }
    Components.ProcKiller { id: killer }
    // pic de charge sur l'historique affiché par la courbe
    readonly property real peak: {
        let m = 0;
        for (const v of Services.SystemStats.cpuHistory) if (v > m) m = v;
        return m;
    }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 10

        // Titre = nom du processeur (repli sur "Processeur" tant que non lu)
        Components.PanelHeader {
            kicker: "Processeur"
            // « Intel Core i7-8086K @ 4.00GHz » : la marque et la fréquence n'apportent rien ici
            title: Services.SystemStats.cpuModel.replace(/^(Intel|AMD)\s+/, "").replace(/\s*@.*$/, "") || "Processeur"
        }

        // --- Diagnostic : ce qui ne marche pas / n'est pas normal ---
        Components.HintBanner {
            visible: Services.SystemStats.cpuTempMax >= 90
            critical: true
            title: "Le processeur est très chaud (" + Services.SystemStats.cpuTempMax.toFixed(0) + "°C)"
            text: "Vérifie le refroidissement (ventirad, pâte thermique, poussière) ou passe en profil Éco (Super + P)."
        }
        Components.HintBanner {
            visible: Services.SystemStats.warmedUp && Services.SystemStats.cpuTempMax <= 0
            title: "Température illisible"
            text: "Aucun capteur du processeur n'est exposé par le noyau. Charge le module du capteur :"
            command: "sudo modprobe coretemp || sudo modprobe k10temp"
        }
        Components.HintBanner {
            visible: Services.SystemStats.raplState === "denied"
            title: "Consommation (W) illisible : droits manquants"
            // 0440 wheel et surtout pas 0444 : lisible par tous, ce compteur
            // permet de deviner des secrets d'autres programmes (PLATYPUS)
            text: "Le noyau réserve le compteur d'énergie à root. Autorise sa lecture au groupe wheel (permanent) :"
            command: "echo 'z /sys/class/powercap/intel-rapl:0/energy_uj 0440 root wheel -' | sudo tee /etc/tmpfiles.d/rapl.conf && sudo systemd-tmpfiles --create /etc/tmpfiles.d/rapl.conf"
        }
        Components.HintBanner {
            visible: Services.SystemStats.lacks("ps")
            title: "Liste des processus indisponible"
            text: "La commande ps est introuvable."
            command: "sudo pacman -S procps-ng"
        }

        // --- Charge en direct : anneau + courbe des dernières minutes ---
        Components.GlassTile {
            width: parent.width
            height: 112 + 28
            radius: Services.Theme.radius

            Row {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 16

                Components.LoadGauge {
                    id: ring
                    size: 112
                    value: Services.SystemStats.cpuLoad
                    color: root.loadColor(Services.SystemStats.cpuLoad)
                    text: Math.round(Services.SystemStats.cpuLoad * 100) + "%"
                    label: "Charge"
                }

                Column {
                    width: parent.width - ring.width - 16
                    height: parent.height
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 14
                        Text {
                            text: "Dernières 2 min"
                            color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold
                        }
                        Text {
                            anchors.right: parent.right
                            text: "pic " + root.pct(root.peak)
                            color: root.loadColor(root.peak); font.pixelSize: 11; font.weight: Font.Bold
                        }
                    }

                    Components.Sparkline {
                        width: parent.width
                        height: 54
                        values: Services.SystemStats.cpuHistory
                        color: root.loadColor(Services.SystemStats.cpuLoad)
                    }

                    Row {
                        width: parent.width
                        spacing: 10

                        Column {
                            width: Services.SystemStats.cpuPowerW > 0 ? (parent.width - 20) / 3 : (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Fréquence"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: Services.SystemStats.cpuFreqGHz > 0 ? Services.SystemStats.cpuFreqGHz.toFixed(2) + " GHz" : "--"
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                                elide: Text.ElideRight; width: parent.width
                            }
                        }
                        Column {
                            visible: Services.SystemStats.cpuPowerW > 0
                            width: visible ? (parent.width - 20) / 3 : 0
                            spacing: 0
                            Text { text: "Conso."; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: Services.SystemStats.cpuPowerW.toFixed(1) + " W"
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                            }
                        }
                        Column {
                            width: Services.SystemStats.cpuPowerW > 0 ? (parent.width - 20) / 3 : (parent.width - 10) / 2
                            spacing: 0
                            Text { text: "Tâches"; color: Services.Theme.textDim; font.pixelSize: 11; font.weight: Font.Bold }
                            Text {
                                text: String(Services.SystemStats.processCount)
                                color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold
                            }
                        }
                    }
                }
            }
        }

        // --- Température et charge moyenne : deux cartes côte à côte ---
        Row {
            id: metrics
            width: parent.width
            spacing: 10
            readonly property real cardW: (width - spacing) / 2
            readonly property real cardH: Math.max(tempCol.implicitHeight, avgCol.implicitHeight) + 28

            Components.GlassTile {
                width: metrics.cardW
                height: metrics.cardH
                radius: Services.Theme.radius

                Column {
                    id: tempCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Row {
                        spacing: 8
                        Components.PanelIcon { size: 24; icon: "󰔏"; color: root.tempColor(Services.SystemStats.cpuTempMax); anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Température"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Moyenne"
                        value: root.tempText(Services.SystemStats.cpuTempAvg)
                        valueColor: root.tempColor(Services.SystemStats.cpuTempAvg)
                        bar: Services.SystemStats.cpuTempAvg / 100
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: Services.SystemStats.cpuTempMaxLabel.length > 0 ? "Max · " + Services.SystemStats.cpuTempMaxLabel : "Plus chaude"
                        value: root.tempText(Services.SystemStats.cpuTempMax)
                        valueColor: root.tempColor(Services.SystemStats.cpuTempMax)
                        bar: Services.SystemStats.cpuTempMax / 100
                    }
                }
            }

            Components.GlassTile {
                width: metrics.cardW
                height: metrics.cardH
                radius: Services.Theme.radius

                Column {
                    id: avgCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Row {
                        spacing: 8
                        Components.PanelIcon { size: 24; icon: "󰓅"; color: Services.Theme.textDim; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Charge moyenne"; color: Services.Theme.text; font.pixelSize: 13; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: "Depuis le démarrage"
                        value: root.pct(Services.SystemStats.cpuAvgBoot)
                        valueColor: root.loadColor(Services.SystemStats.cpuAvgBoot)
                        bar: Services.SystemStats.cpuAvgBoot
                    }
                    Components.MetricRow {
                        width: parent.width
                        label: root.spanLabel(Services.SystemStats.cpuAvg5minSpan)
                        value: root.pct(Services.SystemStats.cpuAvg5min)
                        valueColor: root.loadColor(Services.SystemStats.cpuAvg5min)
                        bar: Services.SystemStats.cpuAvg5min
                    }
                }
            }
        }

        // --- Processus les plus gourmands : % = part de la charge CPU actuelle ---
        Components.GlassCard {
            width: parent.width
            height: procColumn.implicitHeight + 28
            radius: Services.Theme.radius
            elevated: false
            borderOpacity: 0.14

            opacity: 0
            Component.onCompleted: opacity = 1   // fondu d'apparition
            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Column {
                id: procColumn
                anchors.fill: parent
                anchors.margins: 14
                spacing: 4

                Item {
                    width: parent.width
                    height: 22
                    Text { text: "Processus les plus actifs"; color: Services.Theme.textDim; font.pixelSize: 12; font.weight: Font.Bold }
                    Text {
                        anchors.right: parent.right
                        text: "part de la charge actuelle"
                        color: Services.Theme.textDim; font.pixelSize: 11
                    }
                }

                Text {
                    visible: Services.SystemStats.topProcesses.length === 0
                    text: "Mesure en cours…"
                    color: Services.Theme.textDim; font.pixelSize: 12
                    topPadding: 6; bottomPadding: 6
                }

                Repeater {
                    // modèle = nombre de lignes : les délégués sont conservés et juste
                    // mis à jour quand la liste est rafraîchie (au lieu d'être tous
                    // détruits/recréés toutes les quelques secondes -> clignotement,
                    // survol perdu, animations de largeur jamais jouées).
                    model: (Services.SystemStats.topProcesses || []).length
                    delegate: Components.ProcRow {
                        required property int index
                        readonly property var modelData: { const l = Services.SystemStats.topProcesses || []; return l[index] ?? l[l.length - 1] ?? ({}); }
                        width: procColumn.width
                        name: modelData.app || modelData.name
                        sub: (modelData.app && modelData.app !== modelData.name ? modelData.name + " · " : "") + "PID " + modelData.pid
                        valueText: modelData.share >= 10 ? Math.round(modelData.share) + "%" : modelData.share.toFixed(1) + "%"
                        // part réelle de la charge (100 % = tout le CPU utilisé en ce moment)
                        fraction: modelData.share / 100
                        killable: killer.killable(modelData)
                        killArmed: killer.armedPid === String(modelData.pid)
                        onKillRequested: killer.request(modelData.pid)
                    }
                }
            }
        }

        Components.HintBanner {
            visible: Services.SystemStats.lacks("btop")
            title: "btop n'est pas installé"
            text: "Le bouton ci-dessous ouvre le moniteur GNOME à la place. Pour avoir btop :"
            command: "sudo pacman -S btop"
        }

        Components.ActionTile {
            width: parent.width
            icon: "󰄪"
            label: "Moniteur système"
            command: ["sh","-c","for t in kitty foot alacritty wezterm; do command -v $t >/dev/null 2>&1 || continue; case $t in foot) exec foot btop;; wezterm) exec wezterm start btop;; *) exec $t -e btop;; esac; done; exec gnome-system-monitor"]
        }
    }
}
