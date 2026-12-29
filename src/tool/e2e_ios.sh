#!/bin/bash
# Walks the whole app on an iPhone simulator and photographs every step.
# Use: tool/e2e_ios.sh <simulator id> <clip.mp4> [display]     Pictures and exports are in build/e2e_ios/<display>
# [display] picks a screen on phones that have two (see: xcrun simctl io <id> enumerate).
# NOBUILD=1 uses the app built last time; TONGUE=vi walks it in another language. TEST=gallery photographs every screen.
set -u
cd "$(dirname "$0")/.."
S=$1; CLIP=$2; D=${3:-}; P=com.cheepsoft.PerfectCam; BOX=/tmp/hien_e2e; OUT=build/${TEST:-e2e}_ios/${D:-one}
[ -n "${NOBUILD:-}" ] || flutter build ios --simulator --debug -t integration_test/${TEST:-e2e}_test.dart --dart-define=BOX=$BOX --dart-define=ONLY="${ONLY:-}" --dart-define=TONGUE=${TONGUE:-en} || exit 1
rm -rf $BOX "$OUT"; mkdir -p $BOX "$OUT/shots"
cp test/fixtures/photo[123].jpg $BOX/; cp "$CLIP" $BOX/clip.mp4
xcrun simctl terminate "$S" $P 2>/dev/null; xcrun simctl uninstall "$S" $P 2>/dev/null
xcrun simctl install "$S" build/ios/iphonesimulator/Runner.app || exit 1
for p in photos-add photos location; do xcrun simctl privacy "$S" grant $p $P; done
# What Flutter prints goes to the log of the system, not to the console.
xcrun simctl spawn "$S" log stream --style compact --predicate 'process == "Runner" AND eventMessage BEGINSWITH "flutter:"' > "$OUT/run.log" 2>&1 &
CON=$!; trap 'kill $CON 2>/dev/null' EXIT; sleep 1
xcrun simctl launch --terminate-running-process "$S" $P > /dev/null || exit 1
END=$((SECONDS + ${LIMIT:-420}))
while [ $SECONDS -lt $END ]; do
  for n in $(grep -ao 'E2E-SHOT [0-9a-z_]*' "$OUT/run.log" | cut -d' ' -f2); do
    [ -f $BOX/$n.ok ] || { xcrun simctl io "$S" screenshot ${D:+--display=$D} "$OUT/shots/$n.png" > /dev/null 2>&1; touch $BOX/$n.ok; }
  done
  grep -aqE 'E2E-DONE|Some tests failed|All tests passed|\[E\]' "$OUT/run.log" && { sleep 3; break; }
  [[ $(xcrun simctl spawn "$S" launchctl list) == *$P* ]] || { echo 'the app is gone'; break; }
  sleep .3
done
cp $BOX/out_* "$OUT/" 2>/dev/null
xcrun simctl terminate "$S" $P 2>/dev/null
grep -aE 'E2E-(STEP|NOTE|DONE)|PROOF-|TRUTH|EXCEPTION|Exception|Error|overflow|passed|failed|waited' "$OUT/run.log" | cut -c1-260 | head -60
grep -aq 'E2E-DONE' "$OUT/run.log" && ! grep -aqE 'Some tests failed|\[E\]' "$OUT/run.log"
