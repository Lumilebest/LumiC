#!/bin/bash
# Synchronise tout de suite l'écran de connexion avec l'état du shell
# (le shell le fait seul en temps normal, voir services/SddmSync.qml).
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
bar="$here/../quickshell/.config/quickshell/bar"
state="$HOME/.config/lumishell"

read -r dynamic position < <(python3 -I - "$state/store.json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except (OSError, ValueError):
    d = {}
if not isinstance(d, dict):
    d = {}
print(int(bool(d.get("dynamicThemeEnabled", True))), "bottom" if d.get("barBottom") else "top")
PY
)
palette="$bar/config/theme.json"
[[ $dynamic == 1 && -s "$state/dynamic-theme.json" ]] && palette="$state/dynamic-theme.json"
wall="$(awww query 2>/dev/null | sed -n 's/.*currently displaying: image: //p' | head -n1 || true)"
sh "$bar/scripts/sddm-sync.sh" "$palette" "$wall" "$position"
