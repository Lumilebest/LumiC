# Paquet vide. Hyprland demande « xorg-x11-server-Xwayland(x86-64) » ; le
# Xwayland de Bazzite (terra-…) est là mais ne déclare pas ce nom, et refuse
# d'être installé à côté de celui de Fedora. Ceci fait le lien et garde le
# Xwayland de Bazzite, réglé pour les jeux.
Name:           lumic-xwayland
Version:        1
Release:        1
Summary:        Lien entre Hyprland et le Xwayland de Bazzite
License:        MIT
BuildArch:      noarch
Provides:       xorg-x11-server-Xwayland(x86-64) = 26
Requires:       /usr/bin/Xwayland

%description
Déclare le Xwayland de Bazzite sous le nom demandé par Hyprland.

%files
