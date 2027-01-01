#!/usr/bin/env python3
"""Cause d'un échec, en une ligne courte, lue dans la sortie du terminal.

usage : update-why.py <journal>     (lancé par update-session.sh ; rien si inconnue)
Messages de pacman, paru et yay en français et en anglais.
"""
import re
import sys

with open(sys.argv[1], "rb") as f:
    text = f.read().decode("utf-8", "replace")
text = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07", "", text)
text = re.sub(r"[\u00a0\u202f]", " ", text).replace("\u2019", "'").replace("\r", "\n")


def names(pattern):
    found = []
    for m in re.finditer(pattern, text, re.M):
        for n in re.split(r"[ ,]+", m[1].strip()):
            n = n.strip("'\"«»")
            if n and n not in found:
                found.append(n)
    return ", ".join(found[:2]) + ("…" if len(found) > 2 else "")


CAUSES = [
    (r"^(\S+?) ?: /\S.* (?:exists in filesystem|est déjà présent dans le système de fichiers)", "{} : fichiers déjà présents"),
    (r"(?:packages failed to build|la compilation des paquets suivants a échouée) ?: (.+)$", "{} : compilation échouée"),
    (r"(?:failed to build|échec de la compilation de) '([^']+)'", "{} : compilation échouée"),
    (r"(?:error making|erreur lors de la compilation de) ?: (\S+)", "{} : compilation échouée"),
    (r"(\S+?) ?: (?:signature from|la signature de) .*(?:invalid|expired|trust|valide|périmée|confiance)", "{} : signature refusée"),
    (r"(?:unable to satisfy dependency|impossible de satisfaire la dépendance) .* (?:required by|requise par) (\S+)", "{} : dépendance introuvable"),
    (r"(?:target not found|impossible de trouver la cible) ?: (\S+)", "{} : paquet introuvable"),
    (r"(\S+?) ?: (?:missing required signature|signature requise manquante)", "{} : signature manquante"),
    (r"conflicting dependencies|conflit de dépendances", "Des paquets sont en conflit"),
    (r"not enough free disk space|pas assez d'espace libre|espace disque insuffisant", "Espace disque insuffisant"),
    (r"unable to lock database|verrouillage de la base de données impossible", "pacman est déjà utilisé ailleurs"),
    (r"failed to retrieve some files|(?:échec de|lors de la) récupération de certains fichiers", "Téléchargement impossible : essaie d'autres miroirs"),
    (r"invalid or corrupted package|paquet non valide ou corrompu", "Paquet téléchargé corrompu"),
]
for pattern, label in CAUSES:
    if re.search(pattern, text, re.M):
        print(label.format(names(pattern)) if "{}" in label else label)
        break
