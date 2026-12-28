#!/usr/bin/env bash
# Chạy toàn bộ app trên một thiết bị Android rồi chụp màn hình từng bước.
# Dùng: tool/e2e.sh <serial> <clip.mp4>     Ảnh và tệp xuất nằm trong build/e2e/
set -u
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
S=$1; CLIP=$2; OUT=build/e2e; P=app.hienlab.hien; BOX=files/e2e
adb() { command adb -s "$S" "$@"; }
mkdir -p $OUT/shots; rm -f $OUT/shots/*.png $OUT/out_* $OUT/run.log
adb logcat -c
adb install -r -g ${APK:-build/app/outputs/flutter-apk/app-debug.apk} > $OUT/install.log 2>&1 || { cat $OUT/install.log; exit 1; }
adb shell am force-stop $P; adb shell pm clear $P > /dev/null
for p in CAMERA RECORD_AUDIO ACCESS_COARSE_LOCATION POST_NOTIFICATIONS WRITE_EXTERNAL_STORAGE; do adb shell pm grant $P android.permission.$p 2>/dev/null; done
put() { adb push "$1" /data/local/tmp/$2 > /dev/null 2>&1; adb shell "run-as $P sh -c 'cat > $BOX/$2' < /data/local/tmp/$2; rm /data/local/tmp/$2"; }
adb shell run-as $P mkdir -p $BOX
for f in test/fixtures/photo1.jpg test/fixtures/photo2.jpg test/fixtures/photo3.jpg; do put "$f" "$(basename "$f")"; done
put "$CLIP" clip.mp4
adb shell am start -n $P/.MainActivity > /dev/null
END=$((SECONDS + ${LIMIT:-600})); SEEN=0
while [ $SECONDS -lt $END ]; do
  adb logcat -d -v raw -s flutter:I > $OUT/run.log 2>/dev/null
  N=$(wc -l < $OUT/run.log)
  while read -r l; do
    case "$l" in
      *E2E-SHOT*) n=${l##*E2E-SHOT }; n=${n%$'\r'}; [ -f $OUT/shots/$n.png ] || { adb exec-out screencap -p > $OUT/shots/$n.png; adb shell run-as $P touch $BOX/$n.ok < /dev/null; echo "shot $n"; } ;;
    esac
  done < <(tail -n +$((SEEN + 1)) $OUT/run.log)
  SEEN=$N
  grep -qE "E2E-DONE|Some tests failed|All tests passed|\[E\]" $OUT/run.log && break
  sleep .5
done
for f in out_reverse.mp4 out_slow.mp4 out_montage.mp4 out_collage.jpg out_photo.jpg; do adb exec-out run-as $P cat $BOX/$f > $OUT/$f; done
echo "gallery:"; adb shell content query --uri content://media/external/images/media --projection relative_path:_display_name:width:height | grep -a "Pictures/H" | tail -3
grep -E "E2E-(STEP|NOTE|DONE)|EXCEPTION|Exception|Error|passed|failed" $OUT/run.log | cut -c1-240 | head -40
