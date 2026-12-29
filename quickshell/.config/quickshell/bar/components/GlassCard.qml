import QtQuick
import qs.services as Services
// Tuile de menu : aplat plein, coins arrondis, sans bord ni ombre.
// Les dimensions restent pilotées par l'appelant (width/height), le
// composant ne fait qu'habiller la taille qu'on lui donne.
//
// `elevated` et `borderOpacity` sont conservés pour compatibilité avec
// les appelants existants, mais n'ont plus d'effet : le shell n'utilise
// plus d'ombres ni de bordures (plus léger pour le GPU, plus net).

Item {
    id: root

    property real radius: Services.Theme.radius
    property real glassOpacity: 1      // 0 = carte invisible (tuiles enfants indépendantes)
    property real borderOpacity: 0     // compat, sans effet
    property bool elevated: false      // compat, sans effet

    GlassTile {
        anchors.fill: parent
        radius: root.radius
        visible: root.glassOpacity > 0
        color: Qt.rgba(Services.Theme.surface.r, Services.Theme.surface.g, Services.Theme.surface.b, root.glassOpacity * Services.Theme.glassTile)
    }

    default property alias content: inner.data
    Item {
        id: inner
        anchors.fill: parent
    }
}
