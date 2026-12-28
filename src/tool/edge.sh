#!/usr/bin/env bash
# Awkward files, hurried fingers and work called off, on a device: tool/edge.sh <serial> [seconds]
# Needs build/e2e/app-edge.apk (flutter build apk --debug -t integration_test/edge_test.dart) and build/hostile (tool/hostile.py).
set -u
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
S=$1; P=app.hienlab.hien; OUT=build/e2e/edge_$S.log
adb() { command adb -s "$S" "$@" < /dev/null; }
adb uninstall $P > /dev/null; G=-g; [ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -lt 23 ] && G=
adb install -r $G "${APK:-build/e2e/app-edge.apk}" | tail -1
tar -C build/hostile -cf build/hostile.tar . && adb push build/hostile.tar /data/local/tmp/h.tar > /dev/null
for i in 1 2 3; do command adb -s "$S" push test/fixtures/photo$i.jpg /data/local/tmp/ > /dev/null < /dev/null; done
adb shell "chmod 644 /data/local/tmp/h.tar /data/local/tmp/photo*.jpg; run-as $P sh -c 'mkdir -p files/e2e/edge && cp /data/local/tmp/photo1.jpg /data/local/tmp/photo2.jpg /data/local/tmp/photo3.jpg files/e2e/ && cd files/e2e/edge && tar -xf /data/local/tmp/h.tar && ls | wc -l'; rm /data/local/tmp/h.tar /data/local/tmp/photo*.jpg"
adb logcat -G 4M; adb logcat -c; adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 5
END=$((SECONDS + ${2:-900}))
while [ $SECONDS -lt $END ]; do
  adb logcat -d -v raw -s flutter:I AndroidRuntime:E DEBUG:F libc:F > "$OUT" 2> /dev/null
  grep -qE "E2E-DONE|FATAL EXCEPTION|Fatal signal|\[E\]" "$OUT" && break
  adb shell pidof $P > /dev/null || { echo "THE APP IS GONE"; break; }
  sleep 3
done
grep -E "EDGE (FAIL|note)|EDGE-RESULT|FATAL|Fatal signal" "$OUT" | cut -c1-330
grep -c "EDGE ok" "$OUT"; tail -2 "$OUT" | cut -c1-200
