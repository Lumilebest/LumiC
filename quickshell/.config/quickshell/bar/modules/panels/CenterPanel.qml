import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.services as Services
import qs.components as Components
import qs.ui
// Panneau central. En haut : la date et la météo du moment, posées à même la
// matière (l'heure est déjà dans la barre, juste au-dessus), puis la courbe
// des prochaines heures. En bas : calendrier et 3 jours à venir à gauche,
// onglets Notifications / Fonds d'écran à droite.
// Ni Canvas ni timer à la seconde (mise à jour une fois par minute).

Item {
    id: root
    implicitWidth: 692
    implicitHeight: 622

    readonly property var dayNames: ["Dimanche", "Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi"]
    readonly property var monthNames: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property date now: clock.date
    property int page: 0

    // tempC peut être une chaîne ("15" ou "15°C") selon la source : parseFloat
    // en extrait la partie numérique, || 0 couvre l'absence de donnée.
    readonly property int temp: Math.round(parseFloat(Services.Weather.tempC) || 0)
    readonly property color weatherTint: temp >= 28 ? Services.Theme.warning : temp <= 5 ? Services.Theme.accent3 : Services.Theme.popupAccent

    // prévisions : 8 prochaines heures
    readonly property var hours: Services.Weather.hourly ? Services.Weather.hourly.slice(0, 8) : []
    readonly property var hourTemps: hours.map(h => Number(h.tempC) || 0)
    readonly property real hMin: hourTemps.length ? Math.min.apply(null, hourTemps) : 0
    readonly property real hMax: hourTemps.length ? Math.max.apply(null, hourTemps) : 0

    function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }
    // en UTC : le passage à l'heure d'été décalerait d'un jour entre 0 h et 1 h
    function dayOfYear(d) { return Math.round((Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) - Date.UTC(d.getFullYear(), 0, 0)) / 86400000); }
    function weekNumber(d) {
        const date = new Date(d.getTime());
        date.setHours(0, 0, 0, 0);
        date.setDate(date.getDate() + 3 - (date.getDay() + 6) % 7);
        const week1 = new Date(date.getFullYear(), 0, 4);
        return 1 + Math.round(((date - week1) / 86400000 - 3 + (week1.getDay() + 6) % 7) / 7);
    }

    // 3 jours à venir, sur une échelle de température commune
    readonly property var days: Services.Weather.forecast ?? []
    readonly property real dMin: days.length ? Math.min.apply(null, days.map(d => Number(d.min))) : 0
    readonly property real dMax: days.length ? Math.max.apply(null, days.map(d => Number(d.max))) : 1
    function dayLabel(iso, i) {
        if (i === 0) return "Auj.";
        const p = String(iso).split("-");
        return dayNames[new Date(p[0], p[1] - 1, p[2]).getDay()].slice(0, 3) + ".";
    }

    Column {
        anchors.fill: parent
        spacing: 12

        // ============ DATE + MÉTÉO DU MOMENT ============
        Item {
            id: hero
            width: parent.width
            height: 76

            Column {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: -2
                Text {
                    text: root.dayNames[root.now.getDay()]
                    color: Services.Theme.popupAccent
                    font.pixelSize: 15; font.weight: Font.Bold
                }
                Text {
                    text: root.now.getDate() + " " + root.monthNames[root.now.getMonth()]
                    color: Services.Theme.text
                    font.pixelSize: 34; font.weight: Font.Bold
                }
                Text {
                    text: "Semaine " + root.weekNumber(root.now) + "  ·  jour " + root.dayOfYear(root.now)
                    color: Services.Theme.textDim
                    font.pixelSize: 12
                }
            }

            Row {
                anchors.right: parent.right; anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 14
                Text {
                    visible: !Services.Weather.failed
                    anchors.verticalCenter: parent.verticalCenter
                    text: Services.Weather.icon
                    color: root.weatherTint
                    font.pixelSize: 44
                }
                Text {
                    visible: !Services.Weather.failed
                    anchors.verticalCenter: parent.verticalCenter
                    text: isNaN(parseFloat(Services.Weather.tempC)) ? "--" : root.temp + "°"
                    color: Services.Theme.text
                    font.pixelSize: 44; font.weight: Font.Bold
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text {
                        width: Math.min(implicitWidth, Services.Weather.failed ? 330 : 170)
                        elide: Text.ElideRight
                        text: Services.Weather.failed ? (Services.SystemStats.lacks("curl") ? "Météo : curl manquant (" + Services.Distro.command("sudo pacman -S curl") + ")" : "Météo indisponible : wttr.in injoignable")
                                                       : Services.Weather.condition
                        color: Services.Weather.failed ? Services.Theme.warning : Services.Theme.text
                        font.pixelSize: 14; font.weight: Font.Bold
                    }
                    Text {
                        visible: !Services.Weather.failed && Services.Weather.feelsLikeC !== "--"
                        text: "Ressenti " + Services.Weather.feelsLikeC + "°"
                        color: Services.Theme.textDim
                        font.pixelSize: 12
                    }
                    Row {
                        visible: !Services.Weather.failed
                        spacing: 5
                        Text { text: "󰖎"; color: Services.Theme.textDim; font.pixelSize: 12 }
                        Text { text: Services.Weather.humidity + " %"; color: Services.Theme.textDim; font.pixelSize: 12; rightPadding: 6 }
                        Text { text: "󰖝"; color: Services.Theme.textDim; font.pixelSize: 12 }
                        Text { text: Services.Weather.windKmph + " km/h"; color: Services.Theme.textDim; font.pixelSize: 12 }
                    }
                }
            }
        }

        // ============ PROCHAINES HEURES ============
        Components.GlassTile {
            id: hourly
            width: parent.width
            height: 110
            readonly property int n: root.hours.length
            readonly property real cellW: width / Math.max(1, n)
            readonly property real high: 34     // la courbe vit entre ces deux
            readonly property real low: 62      // hauteurs
            function px(i) { return (i + 0.5) * cellW; }
            function py(i) {
                const rel = root.hMax > root.hMin ? (root.hourTemps[i] - root.hMin) / (root.hMax - root.hMin) : 0.5;
                return low - rel * (low - high);
            }
            // courbe lissée passant par chaque heure, prolongée jusqu'aux bords
            readonly property string line: {
                if (n < 2) return "";
                let d = "M 0 " + py(0) + " L " + px(0) + " " + py(0);
                for (let i = 1; i < n; i++) {
                    const mx = (px(i - 1) + px(i)) / 2;
                    d += " C " + mx + " " + py(i - 1) + " " + mx + " " + py(i) + " " + px(i) + " " + py(i);
                }
                return d + " L " + width + " " + py(n - 1);
            }

            Text {
                visible: hourly.n < 2
                anchors.centerIn: parent
                text: "Prévisions indisponibles"
                color: Services.Theme.textDim
                font.pixelSize: 12
            }

            Shape {
                visible: hourly.n >= 2
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"; strokeWidth: 0
                    fillGradient: LinearGradient {
                        x1: 0; y1: hourly.high; x2: 0; y2: hourly.low + 14
                        GradientStop { position: 0; color: root.tint(root.weatherTint, 0.28) }
                        GradientStop { position: 1; color: root.tint(root.weatherTint, 0) }
                    }
                    PathSvg { path: hourly.n < 2 ? "" : hourly.line + " L " + hourly.width + " " + (hourly.low + 14) + " L 0 " + (hourly.low + 14) + " Z" }
                }
                ShapePath {
                    strokeColor: root.weatherTint; strokeWidth: 2
                    fillColor: "transparent"
                    PathSvg { path: hourly.line }
                }
            }

            Repeater {
                model: hourly.n >= 2 ? hourly.n : 0
                delegate: Item {
                    id: cell
                    required property int index
                    readonly property bool first: index === 0
                    x: index * hourly.cellW
                    width: hourly.cellW; height: hourly.height

                    Rectangle {
                        visible: cell.first
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: hourly.py(cell.index) - 5
                        width: 10; height: 10; radius: 5
                        color: root.weatherTint
                        border.width: 2; border.color: Services.Theme.surface
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: hourly.py(cell.index) - 25
                        text: Math.round(root.hourTemps[cell.index] ?? 0) + "°"
                        color: Services.Theme.text
                        font.pixelSize: 13; font.weight: Font.Bold
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 9
                        spacing: 5
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.hours[cell.index]?.icon ?? ""
                            color: cell.first ? root.weatherTint : Services.Theme.text
                            font.pixelSize: 16
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: (root.hours[cell.index]?.time ?? "") + " h"
                            color: cell.first ? root.weatherTint : Services.Theme.textDim
                            font.pixelSize: 12; font.weight: cell.first ? Font.Bold : Font.Medium
                        }
                    }
                }
            }
        }

        // ============ RANGÉE BASSE ============
        Row {
            width: parent.width
            height: parent.height - hero.height - hourly.height - 24
            spacing: 12

            // --- Colonne gauche : calendrier + 3 jours ---
            Column {
                width: 236; height: parent.height
                spacing: 12

                Components.GlassTile {
                    id: calTile
                    width: parent.width
                    height: cal.implicitHeight + 26
                    MiniCalendar { id: cal; x: 14; y: 12; width: parent.width - 28; date: root.now }
                }

                Components.GlassTile {
                    width: parent.width
                    height: parent.height - calTile.height - 12

                    Text {
                        visible: root.days.length === 0
                        anchors.centerIn: parent
                        text: "Prévisions indisponibles"
                        color: Services.Theme.textDim
                        font.pixelSize: 12
                    }
                    Column {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: 16
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 13
                        Repeater {
                            model: root.days
                            delegate: Item {
                                id: dayRow
                                required property var modelData
                                required property int index
                                readonly property real span: Math.max(1, root.dMax - root.dMin)
                                width: parent.width; height: 18
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.dayLabel(dayRow.modelData.day, dayRow.index)
                                    color: dayRow.index === 0 ? Services.Theme.text : Services.Theme.textDim
                                    font.pixelSize: 12; font.weight: Font.Bold
                                }
                                Text {
                                    anchors.right: track.left; anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: dayRow.modelData.min + "°"
                                    color: Services.Theme.textDim
                                    font.pixelSize: 12
                                }
                                Rectangle {
                                    id: track
                                    x: 74; width: parent.width - 74 - 34
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 5; radius: 2.5
                                    color: Services.Theme.bgAlt
                                    Rectangle {
                                        x: parent.width * (Number(dayRow.modelData.min) - root.dMin) / dayRow.span
                                        width: Math.max(5, parent.width * (Number(dayRow.modelData.max) - Number(dayRow.modelData.min)) / dayRow.span)
                                        height: parent.height; radius: 2.5
                                        color: Services.Theme.popupAccent
                                    }
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: dayRow.modelData.max + "°"
                                    color: Services.Theme.text
                                    font.pixelSize: 12; font.weight: Font.Bold
                                }
                            }
                        }
                    }
                }
            }

            // --- Colonne droite : onglets + contenu ---
            Column {
                width: parent.width - 236 - 12
                height: parent.height
                spacing: 10

                Components.ChipRow {
                    id: tabs
                    width: parent.width
                    current: String(root.page)
                    model: [
                        { id: "0", label: "Notifications" + (Services.NotificationsX.history.length > 0 ? "  " + Services.NotificationsX.history.length : "") },
                        { id: "1", label: "Fonds d'écran" }
                    ]
                    onPicked: id => root.page = Number(id)
                }

                Item {
                    width: parent.width
                    height: parent.height - tabs.height - 10
                    // Onglets chargés à la demande (comme le menu Système) : avant,
                    // l'onglet Fonds d'écran était créé même caché, et chaque
                    // ouverture du menu décodait + animait toutes les miniatures
                    // (plusieurs secondes de rendu continu pour rien).
                    Loader { anchors.fill: parent; active: root.page === 0; sourceComponent: NotificationsTab {} }
                    Loader { anchors.fill: parent; active: root.page === 1; sourceComponent: WallpaperTab {} }
                }
            }
        }
    }
}
