#!/bin/bash
# Lancia la prova dei cloud sull'emulatore acceso e controlla che sia stata eseguita davvero (non saltata).
set -uo pipefail
esiti=app/build/outputs/androidTest-results
rm -rf "$esiti"
timeout 600 ./gradlew --no-daemon :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=io.github.guidoaltieri.myphotolibrary.CloudDeviceTest -Pandroid.testInstrumentationRunnerArguments.dav=http://10.0.2.2:8085/
ok=$?
riepilogo=$(grep -rhoE '<testsuite [^>]*>' "$esiti" --include='*.xml')
echo "Esito: ${riepilogo:-nessun risultato}"
[ -n "$riepilogo" ] && ! grep -rq '<skipped' "$esiti" --include='*.xml' || ok=1
echo "Richieste arrivate al server: $(grep -cE 'PROPFIND|PUT|GET' dav.log)"
if [ $ok -ne 0 ]; then
    timeout 30 adb logcat -d | grep -iE 'AndroidRuntime|rclone|myphotolibrary|TestRunner' | tail -120
    tail -20 dav.log
fi
exit $ok
