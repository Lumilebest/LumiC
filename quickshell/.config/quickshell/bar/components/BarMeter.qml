import QtQuick
import qs.services as Services
import qs.ui

// Icône cerclée par sa valeur ; le chiffre n'apparaît qu'en cas d'alerte (ou
// toujours, avec « Chiffres » dans le menu Contrôle).
// Fichier à part et non « component » interne : Qt ne sait pas recharger à
// chaud un composant interne ajouté à un fichier déjà chargé.
Row {
    id: meter
    property string icon: ""
    property real value: 0
    property int level: 0
    property color tint: Services.Theme.text
    spacing: 6
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    TextMetrics { id: pctMetrics; font.family: Services.Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; text: "00" }

    BarRing {
        anchors.verticalCenter: parent.verticalCenter
        icon: meter.icon
        value: meter.value
        tint: meter.level > 0 ? meter.tint : Services.Theme.accent
        iconColor: meter.tint
    }
    Text {
        visible: Services.Store.barPercent || meter.level > 0
        text: Math.round(meter.value * 100)
        // largeur mini de 2 chiffres : la tuile ne danse pas entre 9 et 10
        width: Math.max(implicitWidth, pctMetrics.advanceWidth)
        color: meter.level >= 2 ? Services.Theme.danger : Services.Theme.text
        font.pixelSize: 13; font.weight: Font.Bold
        anchors.verticalCenter: parent.verticalCenter
    }
}
