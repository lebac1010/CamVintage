#!/bin/bash
# Awkward files, hurried fingers and work called off, on an iPhone simulator: tool/edge_ios.sh <simulator id> [parts]
# Needs build/hostile (tool/hostile.py). [parts] is any of looks,cuts,hurry,files; all of them by default.
set -u
cd "$(dirname "$0")/.."
S=$1; P=com.cheepsoft.PerfectCam; BOX=/tmp/hien_edge/edge; OUT=build/edge_ios.log
[ -n "${NOBUILD:-}" ] || flutter build ios --simulator --debug -t integration_test/edge_test.dart --dart-define=BOX=$BOX --dart-define=PART=${2:-all} > build/edge_ios_build.log || { tail -20 build/edge_ios_build.log; exit 1; }
rm -rf /tmp/hien_edge; mkdir -p $BOX; cp build/hostile/* $BOX/; cp test/fixtures/photo[123].jpg /tmp/hien_edge/
xcrun simctl uninstall "$S" $P 2>/dev/null
xcrun simctl install "$S" build/ios/iphonesimulator/Runner.app || exit 1
for p in photos-add location; do xcrun simctl privacy "$S" grant $p $P; done
xcrun simctl spawn "$S" log stream --style compact --predicate 'process == "Runner" AND eventMessage BEGINSWITH "flutter:"' > $OUT 2>&1 &
CON=$!; trap 'kill $CON 2>/dev/null' EXIT; sleep 1
xcrun simctl launch "$S" $P > /dev/null || exit 1
END=$((SECONDS + ${LIMIT:-540}))
while [ $SECONDS -lt $END ]; do
  grep -aqE 'E2E-DONE|Some tests failed|\[E\]' $OUT && break
  [[ $(xcrun simctl spawn "$S" launchctl list) == *$P* ]] || { echo 'THE APP IS GONE'; break; }
  sleep 1
done
xcrun simctl terminate "$S" $P 2>/dev/null
grep -aE 'EDGE (FAIL|note)|EDGE-RESULT' $OUT | sed 's/.*flutter: //' | cut -c1-330
echo "ok: $(grep -ac 'EDGE ok' $OUT)"
