import QtQuick
import qs.services as Services
// Tuile de menu : aplat plein, sans liseré ni ombre : la séparation
// vient du contraste de surface.
// Se comporte comme un Rectangle (mêmes propriétés, mêmes enfants).
// `sheen` est conservé pour compatibilité (sans effet).

Rectangle {
    id: root
    property real sheen: 1

    color: Services.Theme.tileColor
    radius: Services.Theme.radius
}
