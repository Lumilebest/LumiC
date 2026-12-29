import QtQuick
import "."

// Même texte que ui/Text.qml du shell (chiffres à largeur fixe).
Text {
    textFormat: Text.PlainText   // noms et messages venus d'ailleurs : jamais de balises
    color: Theme.text
    font.family: Theme.font
    font.weight: Font.Medium
    font.features: ({ "tnum": 1 })
}
