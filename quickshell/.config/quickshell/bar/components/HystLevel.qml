import QtQuick
// Niveau d'alerte (0 ok, 1 attention, 2 danger) avec hystérésis : il monte
// au seuil mais ne redescend que `margin` plus bas, pour ne pas clignoter
// quand la valeur oscille autour du seuil.
QtObject {
    id: root
    property real value: 0
    property real warn: 1
    property real danger: 1
    property real margin: 0.05
    property int level: 0
    onValueChanged: _update()
    onWarnChanged: _update()
    onDangerChanged: _update()
    function _update() {
        const v = value;
        level = v >= danger || (level === 2 && v >= danger - margin) ? 2
              : v >= warn || (level >= 1 && v >= warn - margin) ? 1 : 0;
    }
}
