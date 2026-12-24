#!/bin/bash
# Apre l'app da spenta con 600 foto su un cloud lento (porta 8086) e conta le miniature arrivate sullo schermo.
set -uo pipefail
P=io.github.guidoaltieri.myphotolibrary
APK=app/build/outputs/apk/debug/app-debug.apk
timeout 120 adb install -r -g "$APK" || exit 1
timeout 60 adb install -r app/build/outputs/apk/androidTest/debug/*.apk || exit 1
ID=$(adb shell pm list instrumentation | grep "$P" | sed 's/instrumentation:\([^ ]*\).*/\1/' | tr -d '\r' | head -1)
APP=$(adb shell pm list instrumentation | grep "$P" | sed 's/.*target=\([^)]*\)).*/\1/' | tr -d '\r' | head -1)
timeout 200 adb shell am instrument -w -e class $P.LargeLibraryTest "$ID" | tee grande.txt
grep -q "^OK (1 test)" grande.txt || { echo "prova con 62.000 foto fallita"; exit 1; }
timeout 150 adb shell am instrument -w -e class $P.ColdStartPrepare -e davlento http://10.0.2.2:8086/ "$ID" | tee prepara.txt
grep -q "^OK (1 test)" prepara.txt || { echo "preparazione fallita"; exit 1; }
adb shell am force-stop "$APP"
adb shell run-as "$APP" rm -rf cache/cloud-thumbs
adb shell logcat -c; mkdir -p avvio; : > lento.log
adb shell am start -W -n "$APP/$P.MainActivity"
T0=$SECONDS
for s in 5 10 20 35; do
    while [ "$SECONDS" -lt "$((T0 + s))" ]; do sleep 0.2; done
    adb exec-out screencap -p > avvio/$s.png
    # celle della griglia (4 colonne) nella parte centrale dello schermo: vuote = tinta unita
    read -r W H < <(identify -format '%w %h\n' avvio/$s.png)
    c=$((W / 4)); n=0; tot=0
    for r in 0 1 2; do for k in 0 1 2 3; do
        d=$(convert avvio/$s.png -crop "$((c / 2))x$((c / 3))+$((k * c + c / 4))+$((H / 3 + r * c))" +repage -colorspace Gray -format '%[fx:standard_deviation*1000]' info:)
        tot=$((tot + 1)); [ "${d%.*}" -ge 8 ] && n=$((n + 1))
    done; done
    [ -z "${CI:-}" ] || echo "SCHERMATA $s $(convert avvio/$s.png -resize 540x -quality 60 jpg:- | base64 -w0)"
    echo "AVVIO dopo ${s} s: $n celle su $tot con la foto, $(grep -c GET lento.log) letture dal cloud, $(grep -c '" 429' lento.log) rifiutate"
done
[ "$n" -ge 11 ] && exit 0
adb logcat -d | grep -iE "AndroidRuntime|rclone" | tail -40
tail -30 lento.log; adb shell run-as "$APP" cat files/icloud.log | tail -40
exit 1
