#!/bin/bash
# Prepara un simulatore con le foto di prova: simulators.sh NOME CARTELLA_FOTO APP → stampa l'identificativo
set -euo pipefail
name=$1 seed=$2 app=$3 id=io.github.guidoaltieri.myphotolibrary
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
d = json.load(sys.stdin)["devices"]
f = [(tuple(map(int, re.findall(r"\d+", r.split("iOS-")[1]))), v["name"], v["udid"]) for r, l in d.items() if "iOS-" in r for v in l if sys.argv[1] in v["name"]]
print(max(f)[2] if f else "")' "$name")
[ -n "$udid" ] || { echo "nessun simulatore «$name»" >&2; exit 1; }
{
  xcrun simctl boot "$udid" || true
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
  find "$seed" -type f -print0 | sort -z | xargs -0 -n 25 xcrun simctl addmedia "$udid"
  xcrun simctl install "$udid" "$app"
  xcrun simctl privacy "$udid" grant photos "$id"
} >&2
echo "$udid"
