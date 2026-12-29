import QtQuick
import qs.services as Services
// Îlot de la barre : regroupe des modules, sans fond propre. La matière qui
// les porte est dessinée d'un seul tenant derrière eux (Goo, shell.qml).

Item {
    id: root

    property real notchRadius: 0   // conservé pour compat API
    property real bodyHeight: 46
    property bool notchTop: true   // conservé pour compat API

    implicitHeight: bodyHeight
    // Largeur par défaut = largeur *souhaitée* (implicitWidth) du contenu
    // le plus large, jamais childrenRect : childrenRect lit la taille
    // *réelle* des enfants, qui dépend (via les ancres) de la largeur de
    // l'îlot lui-même -> boucle de liaison (doc Quickshell « Item Size
    // and Position »). Les îlots de la barre la redéfinissent de toute
    // façon à partir de leur rangée de modules.
    implicitWidth: {
        let w = 0;
        for (const c of contentItem.children)
            if (c.visible) w = Math.max(w, c.implicitWidth);
        return w + 12;
    }
    Behavior on implicitWidth { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    default property alias content: contentItem.children
    property alias contentArea: contentItem
    Item {
        id: contentItem
        anchors.fill: parent
        anchors.leftMargin: 5
        anchors.rightMargin: 5
    }
}
