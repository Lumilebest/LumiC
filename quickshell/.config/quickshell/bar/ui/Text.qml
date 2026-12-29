import QtQuick as QQ
import qs.services as Services
// Texte par défaut du shell. `import qs.ui`, placé en DERNIER import, fait
// que « Text » désigne ce type et non celui de QtQuick : la police est donc
// la même partout sans la répéter. (Qt.application.font est en lecture seule
// en QML : y écrire est sans effet.)
// PlainText : le texte vient souvent de l'extérieur (notifications, titres de
// musique, SSID…). Interprété comme du HTML, un <img src="http…"> partirait sur
// le réseau. Un texte mis en forme déclare lui-même Text.StyledText.
// tnum = chiffres à largeur fixe : les valeurs ne font plus danser les tuiles.
QQ.Text {
    textFormat: QQ.Text.PlainText
    font.family: Services.Theme.fontFamily
    font.weight: QQ.Font.Medium
    font.features: ({ "tnum": 1 })
}
