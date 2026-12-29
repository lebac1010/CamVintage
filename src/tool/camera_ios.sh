#!/bin/bash
# Tries the camera of a real, unlocked iPhone. Allow the camera and the microphone on the phone when it asks.
# Use: tool/camera_ios.sh <device id> <team id>     Results: build/camera_ios. NOBUILD=1 uses the app built last time.
set -u
cd "$(dirname "$0")/.."
S=$1; P=com.cheepsoft.PerfectCam; OUT=build/camera_ios
[ -n "${NOBUILD:-}" ] || FLUTTER_XCODE_DEVELOPMENT_TEAM=$2 flutter build ios --profile -t integration_test/camera_test.dart --dart-define=ONLY="${ONLY:-}" || exit 1
rm -rf $OUT; mkdir -p $OUT
start() { xcrun devicectl device process launch --device "$S" "$@" > $OUT/launch.txt 2>&1 || cat $OUT/launch.txt; }
fetch() { xcrun devicectl device copy from --device "$S" --domain-type appDataContainer --domain-identifier $P --source "Library/Application Support/camera_test$1" --destination $OUT$1 > /dev/null 2>&1; }
OLD=
if [ -z "${ATTACH:-}" ]; then # ATTACH=1 follows a run that is already going.
  xcrun devicectl device install app --device "$S" build/ios/iphoneos/Runner.app || exit 1
  fetch /log.txt; OLD=$(head -1 $OUT/log.txt 2>/dev/null); rm -f $OUT/log.txt # What the last run said.
  start --terminate-existing $P
fi
END=$((SECONDS + ${LIMIT:-560})); AWAY=
while [ $SECONDS -lt $END ]; do
  fetch /log.txt
  [ "$(head -1 $OUT/log.txt 2>/dev/null)" = "$OLD" ] && { sleep 1; continue; }
  if [ -z "$AWAY" ] && grep -q AWAY $OUT/log.txt 2>/dev/null; then AWAY=1; start com.apple.Preferences; sleep 5; start $P; fi
  grep -q CAM-DONE $OUT/log.txt 2>/dev/null && break
  sleep 2
done
fetch ''
cat $OUT/log.txt
grep -q 'RESULT.* 0 failed' $OUT/log.txt
