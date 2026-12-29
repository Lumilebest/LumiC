import QtQuick
import qs.services as Services
// La matière de la barre et de ses menus. Dessinée dans deux fenêtres (barre
// et menu) à partir des mêmes formes (PopupManager), donc sans couture.
Goo {
    // Un bord d'îlot recouvert par le menu se retire à l'intérieur : deux bords
    // presque confondus se souderaient en une bosse au lieu d'un trait droit.
    function tuck(i) {
        const d = Services.PopupManager.drop, m = 28;
        if (d.z <= 0 || i.z <= 0) return i;
        const dl = d.x - d.z, dr = d.x + d.z;
        let l = i.x - i.z, r = i.x + i.z;
        const cover = v => Math.max(0, Math.min(1, 1 + v / 6));   // progressif : pas de saut
        if (r > dl + m) r += (Math.min(r, dr - m) - r) * cover(dr - r);
        if (l < dr - m) l += (Math.max(l, dl + m) - l) * cover(l - dl);
        return r - l < 2 ? i : Qt.vector4d((l + r) / 2, i.y, (r - l) / 2, i.w);
    }
    flip: Services.Theme.barBottom ? 1 : 0
    film: 0.01
    k: 24
    b0: tuck(Services.PopupManager.islandL)
    b1: tuck(Services.PopupManager.islandC)
    b2: tuck(Services.PopupManager.islandR)
    b4: Services.PopupManager.drop
    radii: Qt.vector4d(20, 10, Services.Theme.radius + 4, 0)
}
