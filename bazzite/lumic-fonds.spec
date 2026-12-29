# Paquet vide. SDDM demande « desktop-backgrounds-compat », dont les fichiers
# (/usr/share/backgrounds/default…) sont déjà dans Bazzite, avec ses propres
# images : rpm-ostree refuse de les remplacer et annule toute l'installation.
Name:           lumic-fonds
Version:        1
Release:        1
Summary:        Lien entre SDDM et les fonds d'écran de Bazzite
License:        MIT
BuildArch:      noarch
Provides:       desktop-backgrounds-compat = 45
Provides:       system-backgrounds-compat = 45

%description
Déclare les fonds d'écran de Bazzite sous le nom demandé par SDDM.

%files
