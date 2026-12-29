#!/bin/bash
# Leaves the app twice during an export, then hands it a picture the way the share extension does: tool/leave_ios.sh <simulator id> <clip.mp4>
set -u
cd "$(dirname "$0")/.."
S=$1; P=com.cheepsoft.PerfectCam; BOX=/tmp/hien_leave; OUT=build/leave_ios.log
[ -n "${NOBUILD:-}" ] || flutter build ios --simulator --debug -t integration_test/leave_test.dart > build/leave_ios_build.log || { tail -20 build/leave_ios_build.log; exit 1; }
rm -rf $BOX $OUT; mkdir -p $BOX; cp "$2" $BOX/clip.mp4
xcrun simctl uninstall "$S" $P 2>/dev/null
xcrun simctl install "$S" build/ios/iphonesimulator/Runner.app || exit 1
xcrun simctl spawn "$S" log stream --style compact --predicate 'process == "Runner" AND eventMessage BEGINSWITH "flutter:"' > $OUT 2>&1 &
CON=$!; trap 'kill $CON 2>/dev/null' EXIT; sleep 1
xcrun simctl launch "$S" $P > /dev/null || exit 1
away() { xcrun simctl launch "$S" com.apple.Preferences > /dev/null; sleep 6; xcrun simctl launch "$S" $P > /dev/null; }
END=$((SECONDS + 150)); a=; b=; d=
while [ $SECONDS -lt $END ]; do
  grep -aqE 'LEAVE-DONE|\[E\]|Some tests failed' $OUT && break
  [ -z "$a" ] && grep -aq 'LEAVE-ME 1' $OUT && { a=1; away; }
  [ -z "$b" ] && grep -aq 'LEAVE-ME 2' $OUT && { b=1; away; }
  [ -z "$d" ] && grep -aq 'SHARE-ME' $OUT && { d=1
    G=$(xcrun simctl get_app_container "$S" $P groups | awk '/group.com.cheepsoft.PerfectCam/{print $2}'); mkdir -p "$G/arrivals"; cp test/fixtures/photo2.jpg "$G/arrivals/"; away; }
  sleep .2
done
sleep 3 # What fails while the test is put away is told after LEAVE-DONE.
xcrun simctl terminate "$S" $P 2>/dev/null
sed 's/.*flutter: //' $OUT | cut -c1-300 | tail -40
grep -aq LEAVE-DONE $OUT && ! grep -aqE 'Some tests failed|\[E\]' $OUT
