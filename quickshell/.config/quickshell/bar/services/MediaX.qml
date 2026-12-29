pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

// Player MPRIS actif (musique/vidéo/podcast peu importe la source).

Singleton {
    id: root

    property MprisPlayer player: Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0] ?? null

    property string title: player?.trackTitle ?? ""
    property string artist: player?.trackArtist ?? ""
    property string album: player?.trackAlbum ?? ""
    // vient de n'importe quel lecteur ou page web : ni http en clair, ni autre protocole
    property string artUrl: /^(file|https|data):/i.test(player?.trackArtUrl ?? "") ? player.trackArtUrl : ""
    property bool playing: player?.isPlaying ?? false
    property real position: player?.position ?? 0
    property real length: player?.length ?? 0
    property bool canGoNext: player?.canGoNext ?? false
    property bool canGoPrevious: player?.canGoPrevious ?? false

    property bool canSeek: player?.canSeek ?? false

    function playPause() { if (player && player.canTogglePlaying) player.isPlaying = !player.isPlaying; }
    function next() { player?.next(); }
    function previous() { player?.previous(); }
    function seek(pos) { if (player && canSeek) player.position = pos; }
}
