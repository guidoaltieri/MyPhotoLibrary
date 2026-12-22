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
  # appena acceso, il simulatore a volte rifiuta qualche foto: si riprova solo con quelle
  python3 - "$udid" "$seed" <<'PY'
import pathlib, re, subprocess, sys, time
udid, seed = sys.argv[1:]
todo = sorted(str(p) for p in pathlib.Path(seed).rglob("*") if p.is_file())
for turn in range(6):
    failed = []
    for i in range(0, len(todo), 25):
        part = todo[i:i + 25]
        r = subprocess.run(["xcrun", "simctl", "addmedia", udid, *part], capture_output=True, text=True)
        if r.returncode:
            names = set(re.findall(r"Failed to import '([^']+)'", r.stderr))
            failed += [f for f in part if f in names] or part
    if not failed:
        sys.exit(0)
    print("da riprovare:", len(failed), file=sys.stderr)
    todo = failed
    time.sleep(10)
sys.exit("alcune foto non sono entrate nel simulatore")
PY
  xcrun simctl install "$udid" "$app"
  # il permesso alle foto a volte non ha effetto: si controlla che l'app legga davvero, se no si riavvia il simulatore
  ok=
  for turn in 1 2 3 4; do
    xcrun simctl privacy "$udid" grant photos "$id"
    sleep 3
    xcrun simctl launch "$udid" "$id" || true
    for _ in $(seq 12); do
      sleep 5
      db=$(find "$(xcrun simctl get_app_container "$udid" "$id" data)" -name '*.db' -path '*Application Support*' | head -1)
      n=$([ -n "$db" ] && sqlite3 -readonly "$db" 'SELECT COUNT(*) FROM media' 2>/dev/null || echo 0)
      [ "${n:-0}" -gt 0 ] && { ok=1; break; }
    done
    xcrun simctl terminate "$udid" "$id" || true
    echo "foto lette dall'app: ${n:-0} (giro $turn)"
    [ -n "$ok" ] && break
    xcrun simctl shutdown "$udid"; sleep 5; xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" -b
  done
  [ -n "$ok" ] || { echo "l'app non riesce a leggere le foto del simulatore"; exit 1; }
} >&2
echo "$udid"
