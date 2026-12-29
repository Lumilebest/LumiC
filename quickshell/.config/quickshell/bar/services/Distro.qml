pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Système sous le shell : Arch / CachyOS (pacman) ou Bazzite et autres Fedora
// atomiques (rpm-ostree, /usr en lecture seule).

Singleton {
    id: root

    property bool ostree: false
    // text() force la lecture tout de suite (blockLoading) : la réponse est
    // connue avant que les autres services ne s'en servent
    Component.onCompleted: { marker.text(); root.ostree = marker.loaded; }
    FileView { id: marker; path: "/run/ostree-booted"; blockLoading: true; printErrors: false }

    // paquets dont le nom change chez Fedora
    readonly property var _rpm: ({ "networkmanager": "NetworkManager", "intel-gpu-tools": "igt-gpu-tools" })

    // Commande d'installation montrée dans un bandeau, écrite pour Arch :
    // convertie ici, rendue telle quelle si elle n'installe rien.
    function command(cmd) {
        if (!root.ostree) return cmd;
        return cmd.replace(/sudo pacman -S (--needed )?([^&|;]+?)(?=\s*(?:[&|;)]|$))/g, (m, opt, names) =>
            "rpm-ostree install " + names.split(/\s+/).map(n => root._rpm[n] ?? n).join(" "));
    }
}
