pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// API Pipewire native de Quickshell pour volume/mute/périphériques.

Singleton {
    id: root

    property PwNode sink: Pipewire.defaultAudioSink
    property PwNode source: Pipewire.defaultAudioSource

    property real volume: sink?.audio?.volume ?? 0
    property bool muted: sink?.audio?.muted ?? false
    property real micVolume: source?.audio?.volume ?? 0
    property bool micMuted: source?.audio?.muted ?? false

    // --- Sélection du périphérique de sortie/entrée ---
    // isStream=false + isSink=true/false distingue les vrais périphériques
    // matériels (cartes son, casques, micros) des flux d'application.
    // Pipewire.ready garde contre une liste incomplète avant la fin de
    // la synchronisation initiale avec le serveur.
    readonly property var availableSinks: Pipewire.ready ? Pipewire.nodes.values.filter(n =>
        !n.isStream && n.isSink && n.audio !== null
    ) : []
    readonly property var availableSources: Pipewire.ready ? Pipewire.nodes.values.filter(n =>
        !n.isStream && !n.isSink && n.audio !== null
    ) : []

    // Applications en train de jouer du son (volume par application)
    readonly property var appStreams: Pipewire.ready ? Pipewire.nodes.values.filter(n =>
        (n.type & PwNodeType.AudioOutStream) === PwNodeType.AudioOutStream && n.audio !== null
        && !["quickshell", "qs", "cava"].includes((root.streamLabel(n) || "quickshell").toLowerCase())
    ) : []
    function streamLabel(n) {
        const p = n?.properties ?? {};
        return (p["application.name"] || n?.name || "").toString();
    }

    function setDefaultSink(node) {
        Pipewire.preferredDefaultAudioSink = node;
    }
    function setDefaultSource(node) {
        Pipewire.preferredDefaultAudioSource = node;
    }
    function deviceLabel(node) {
        return node.description || node.nickname || node.name || "Périphérique";
    }

    function setVolume(v) {
        if (sink?.ready && sink?.audio) sink.audio.volume = Math.max(0, Math.min(1, v));
    }
    function toggleMute() {
        if (sink?.ready && sink?.audio) sink.audio.muted = !sink.audio.muted;
    }
    function setMicVolume(v) {
        if (source?.ready && source?.audio) source.audio.volume = Math.max(0, Math.min(1, v));
    }
    function toggleMicMute() {
        if (source?.ready && source?.audio) source.audio.muted = !source.audio.muted;
    }

    // suivis avant filtrage : leurs propriétés (nom d'appli) n'arrivent qu'une fois suivis
    readonly property var _outStreams: Pipewire.ready ? Pipewire.nodes.values.filter(n =>
        (n.type & PwNodeType.AudioOutStream) === PwNodeType.AudioOutStream) : []
    PwObjectTracker {
        objects: [root.sink, root.source].concat(root.availableSinks).concat(root.availableSources).concat(root._outStreams).filter(o => o !== null)
    }
}
