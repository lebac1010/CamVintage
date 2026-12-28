#!/usr/bin/env bash
# Xuất cùng một phim nhiều lần để tìm bộ mã hoá, giải mã lỗi thất thường.
# Dùng: tool/soak.sh <serial> <clip.mp4>   Cần dựng app-debug.apk từ integration_test/soak_test.dart. Nhật ký: build/e2e/soak.log
set -u
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
S=$1; P=app.hienlab.hien; O=build/e2e/soak.log
adb() { command adb -s "$S" "$@" < /dev/null; }
adb install -r -g build/app/outputs/flutter-apk/app-debug.apk | tail -1
adb shell pm clear $P > /dev/null; adb logcat -G 16M; adb logcat -c
adb push "$2" /data/local/tmp/clip.mp4 > /dev/null
adb shell "run-as $P sh -c 'mkdir -p files/e2e; cat > files/e2e/clip.mp4' < /data/local/tmp/clip.mp4"
adb shell am start -n $P/.MainActivity > /dev/null
END=$((SECONDS + ${LIMIT:-900}))
while [ $SECONDS -lt $END ]; do adb logcat -d -s flutter:I | grep -qE "SOAK-DONE|tests failed|\[E\]" && break; sleep 3; done
adb logcat -d -v time > $O
grep -aoE "SOAK.*|Some tests failed.*" $O; grep -a -A14 "hien.reel" $O | cut -c1-170 | head -60
