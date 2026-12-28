#!/usr/bin/env bash
# Exports a video, leaves the app at once, and checks that the file still lands in the gallery.
# Usage: tool/background.sh <serial>     Needs the app installed and at least one video on the phone.
set -u
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
S=$1; OUT=build/e2e/arrivals; P=app.hienlab.hien
adb() { command adb -s "$S" "$@" < /dev/null; }
mkdir -p $OUT
last() { adb shell content query --uri content://media/external/video/media --projection _id --sort "_id" | tail -1 | grep -oE '_id=[0-9]+' | cut -d= -f2; }
press() {
  local b
  for _ in 1 2 3 4 5 6; do
    adb shell uiautomator dump /sdcard/u.xml > /dev/null 2>&1
    b=$(adb shell cat /sdcard/u.xml | grep -oE "(content-desc|text)=\"$1\"[^>]*bounds=\"[^\"]*\"" | head -1 | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | tr '[],' '   ')
    [ -n "$b" ] && break; sleep 1
  done
  [ -n "$b" ] || { echo "NOT ON SCREEN: $1"; return 1; }
  set -- $b; adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2))
}
for p in POST_NOTIFICATIONS READ_MEDIA_VIDEO READ_MEDIA_IMAGES; do adb shell pm grant $P android.permission.$p 2> /dev/null; done
WAS=$(last); [ -n "$WAS" ] || { echo "no video on the phone"; exit 1; }
adb shell am force-stop $P; adb logcat -c
V=content://media/external/video/media/$WAS
adb shell am start -W -n $P/.MainActivity -a android.intent.action.SEND -d $V -t video/mp4 --eu android.intent.extra.STREAM $V --grant-read-uri-permission > /dev/null
sleep 6; press 'Done' || exit 1
sleep 3; adb shell input tap 187 1560; sleep 3        # the newest picture on the light table, 1080x2400
press 'Export or share' || exit 1
sleep 2; press 'Save to phone' || exit 1
sleep 2; adb shell input keyevent HOME; T=$SECONDS
sleep 2; adb shell cmd statusbar expand-notifications; sleep 2; adb exec-out screencap -p > $OUT/6_background.png; adb shell cmd statusbar collapse
adb shell dumpsys activity services $P | grep -qE "isForeground=true" && echo "OK foreground service" || echo "NO foreground service"
while [ $((SECONDS - T)) -lt 150 ]; do
  NOW=$(last); [ "$NOW" != "$WAS" ] && { echo "OK new video $NOW after $((SECONDS - T)) s behind other apps"; break; }
  sleep 2
done
[ "$(last)" != "$WAS" ] || echo "FAILED: no new video"
adb shell dumpsys activity activities | grep -m1 topResumed | grep -q $P && echo "FAILED: the app came forward by itself"
sleep 2; adb shell dumpsys activity services $P | grep -q "isForeground=true" && echo "FAILED: service still running" || echo "OK service gone"
adb logcat -d -s AndroidRuntime:E flutter:I | tail -5
