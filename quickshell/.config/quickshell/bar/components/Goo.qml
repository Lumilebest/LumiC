import QtQuick
import Quickshell
import qs.services as Services
// Matière visqueuse (shaders/goo.frag) : jusqu'à 5 formes qui se soudent
// quand elles s'approchent. b0..b4 = (centre x, centre y, demi-largeur,
// demi-hauteur), y compté depuis le bord auquel la matière est accrochée.
// Aucune animation propre : ne se redessine que si une forme bouge.
ShaderEffect {
    property vector4d b0: Qt.vector4d(0, 0, 0, 0)
    property vector4d b1: Qt.vector4d(0, 0, 0, 0)
    property vector4d b2: Qt.vector4d(0, 0, 0, 0)
    property vector4d b3: Qt.vector4d(0, 0, 0, 0)
    property vector4d b4: Qt.vector4d(0, 0, 0, 0)
    // arrondis : x pour b0 b1 b2, y pour b3, z pour b4
    property vector4d radii: Qt.vector4d(20, 20, 20, 0)
    // décalage dans un repère partagé : deux surfaces qui reçoivent les mêmes
    // formes dessinent ainsi deux morceaux de la même matière, sans couture
    property point off: Qt.point(0, 0)
    property real k: 24
    property real film: 0
    property real flip: 0
    property real gloss: 1
    property real shadow: 0
    property color fill: Services.Theme.gooColor
    property color glow: Services.Theme.accent
    readonly property size res: Qt.size(width, height)

    blending: true
    fragmentShader: "file://" + Quickshell.shellPath("shaders/goo.frag.qsb")
}
