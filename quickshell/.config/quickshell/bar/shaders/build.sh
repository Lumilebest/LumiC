#!/bin/sh
# Recompile les shaders (paquet qt6-shadertools). À lancer après avoir
# modifié un .frag ; les .qsb sont versionnés, inutile pour une installation.
set -e
cd "$(dirname "$0")"
for f in *.frag; do
    /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$f.qsb" "$f"
done
