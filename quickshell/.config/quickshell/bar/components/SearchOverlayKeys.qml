import QtQuick

// Navigation clavier partagée par les overlays de type "recherche +
// liste" (Launcher, ClipboardLauncher) : ↑/↓ déplacent la sélection,
// Entrée active l'élément sélectionné, Échap ferme. Évite de dupliquer
// ce bloc dans chaque Keys.onPressed de TextInput.
//
// Usage dans le TextInput de recherche :
//   Components.SearchOverlayKeys {
//       id: overlayKeys
//       onMoveSelection: delta => root.moveSelection(delta)
//       onActivateSelected: root.activateSelected()
//       onCloseRequested: root.close()
//   }
//   ...
//   Keys.onPressed: event => overlayKeys.handle(event)

QtObject {
    signal moveSelection(int delta)
    signal activateSelected()
    signal closeRequested()

    function handle(event) {
        if (event.key === Qt.Key_Escape) {
            closeRequested();
            event.accepted = true;
        } else if (event.key === Qt.Key_Down) {
            moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up) {
            moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            activateSelected();
            event.accepted = true;
        }
    }
}
