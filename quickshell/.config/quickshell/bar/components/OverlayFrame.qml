import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services as Services
import qs.components as Components
// Base commune pour les overlays plein écran de type "launcher"
// (sélecteur d'applications, presse-papiers...) : fenêtre layer-shell
// Overlay par écran, fond assombri cliquable pour fermer, card centrée
// en fondu. Le contenu est injecté via `content`.
//
// Usage :
//   OverlayFrame {
//     visible: someCondition
//     namespace: "lumishell-xxx"
//     onDismissed: someCondition = false
//     onShown: if (loadedItem) loadedItem.resetOnShow()   // optionnel
//     content: Item {
//       property alias focusTarget: input   // focus auto à l'ouverture
//       function resetOnShow() { input.text = ""; }   // optionnel
//       TextInput { id: input }
//     }
//   }

PanelWindow {
    id: root

    property string namespaceId: "lumishell-overlay"
    property real cardWidth: 600
    property real cardMaxHeight: 460
    property real cardTopFraction: 0.16
    default property alias content: contentLoader.sourceComponent
    // Item racine du contenu une fois chargé ; si cet Item déclare une
    // propriété `focusTarget: Item`, elle reçoit le focus clavier à
    // chaque ouverture (voir signal `shown` plus bas).
    readonly property Item loadedItem: contentLoader.item
    signal dismissed()
    // Émis à chaque transition false -> true de `visible` (après un
    // court délai pour laisser la surface Wayland être mappée côté
    // compositeur avant de réclamer le focus clavier — cf. notes du
    // projet sur HyprlandFocusGrab). Mutualise le pattern "reset du
    // focus à l'ouverture" répété dans chaque overlay (Launcher,
    // ClipboardLauncher) plutôt que de le dupliquer.
    signal shown()

    onVisibleChanged: if (root.visible) shownTimer.restart()
    Timer {
        id: shownTimer
        interval: 20
        onTriggered: {
            if (!root.visible) return;
            root.shown();
            // Focus automatique si le contenu expose focusTarget.
            if (root.loadedItem && root.loadedItem.focusTarget) {
                root.loadedItem.focusTarget.forceActiveFocus();
            }
        }
    }

    WlrLayershell.namespace: root.namespaceId
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusiveZone: 0
    color: "transparent"

    anchors { top: true; bottom: true; left: true; right: true }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)
        Behavior on color { ColorAnimation { duration: 180 } }
        MouseArea {
            anchors.fill: parent
            onClicked: root.dismissed()
        }
    }

    Components.GlassCard {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * root.cardTopFraction
        // Taille adaptative au contenu : largeur bornée par cardWidth
        // (limite haute voulue par l'appelant) mais jamais plus que ce
        // que le contenu a réellement besoin ; hauteur dérivée direc-
        // tement de implicitHeight du contenu chargé, avec juste le
        // padding (32) ajouté par cette carte.
        width: Math.min(root.cardWidth, parent.width - 64)
        height: Math.min(root.cardMaxHeight, (contentLoader.item?.implicitHeight ?? 200) + 32)
        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        opacity: root.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        // Empêche un clic DANS la card de se propager au fond (fermeture).
        MouseArea { anchors.fill: parent }

        Loader {
            id: contentLoader
            anchors.fill: parent
            anchors.margins: 16
        }
    }
}
