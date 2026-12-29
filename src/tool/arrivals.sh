#!/usr/bin/env bash
# Mở app bằng lối tắt, bằng ảnh chia sẻ từ app khác, và gửi ảnh ra app khác, rồi chụp màn hình từng cách.
# Dùng: tool/arrivals.sh <serial> [moi]     Cần cài app sẵn (bất kỳ bản nào) và có ảnh trong album RetroReel của máy.
set -u
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
S=$1; OUT=build/e2e/arrivals; P=app.hienlab.hien
adb() { command adb -s "$S" "$@" < /dev/null; }
mkdir -p $OUT; rm -f $OUT/*.png
snap() { sleep "${2:-5}"; adb exec-out screencap -p > $OUT/$1.png; echo "$1: $(adb shell dumpsys activity activities | grep -m1 -oE '(topResumed|mResumed)Activity.*' | grep -oE '[a-z.]+/[A-Za-z.]+')"; }
go() { adb shell am start -W -n $P/.MainActivity "$@" > /dev/null; }
adb shell am force-stop $P
adb shell pm grant $P android.permission.POST_NOTIFICATIONS 2> /dev/null
# Lần đầu mở: đi qua ba trang chào (nút ở góc dưới phải, tính theo màn 1080x2400).
if [ "${2:-}" = moi ]; then go -a android.intent.action.MAIN; snap 0_welcome 8; for _ in 1 2 3; do adb shell input tap 915 2175; sleep 1.5; done; snap 0_home 2; adb shell am force-stop $P; fi
go -a app.hienlab.hien.GO -d hien://go/camera; snap 1_camera_cold 9
adb shell input keyevent BACK; sleep 1
go -a app.hienlab.hien.GO -d hien://go/post; snap 2_post
ID=$(adb shell content query --uri content://media/external/images/media --projection _id | tail -1 | grep -oE '_id=[0-9]+' | cut -d= -f2)
U=content://media/external/images/media/$ID
go -a android.intent.action.SEND -d $U -t image/jpeg --eu android.intent.extra.STREAM $U --grant-read-uri-permission; snap 3_shared_photo 7
# Từ bàn chỉnh về, mở tấm đó, bấm Đăng rồi Ứng dụng khác: bảng chia sẻ của máy phải nhận được ảnh.
# Chạm một nút theo nhãn. Trả lỗi khi không thấy.
press() {
  adb shell uiautomator dump /sdcard/u.xml > /dev/null
  local b; b=$(adb shell cat /sdcard/u.xml | grep -oE "content-desc=\"$1\"[^>]*bounds=\"[^\"]*\"" | head -1 | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | tr '[],' '   ')
  [ -n "$b" ] || { echo "KHÔNG THẤY NÚT: $1"; return 1; }
  set -- $b; adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2))
}
top() { adb shell dumpsys activity activities | grep -m1 -E "topResumed|mResumedActivity"; }
press 'Done'; sleep 3; adb shell input tap 187 1560; sleep 3; adb shell input tap 975 2197; snap 3b_publish 4
# Bảng chia sẻ của máy, rồi gửi thẳng một video sang YouTube: tệp phải thật sự tới tay ứng dụng kia.
press 'Choose where to post'; snap 3c_sheet 8; top | grep -qiE 'chooser|resolver' && echo "OK bảng chia sẻ" || echo "LỖI bảng chia sẻ"
adb shell am force-stop $P
VID=$(adb shell content query --uri content://media/external/video/media --projection _id | tail -1 | grep -oE '_id=[0-9]+' | cut -d= -f2)
if [ -n "$VID" ] && adb shell pm path com.google.android.youtube | grep -q package; then
  V=content://media/external/video/media/$VID
  go -a android.intent.action.SEND -d $V -t video/mp4 --eu android.intent.extra.STREAM $V --grant-read-uri-permission; sleep 7
  press 'Done'; sleep 4; adb shell input tap 187 1560; sleep 3; adb shell input tap 975 2197; sleep 4
  press 'Post to YouTube'; snap 5_youtube 25
  adb logcat -d | grep -a "START u0" | grep -q 'act=android.intent.action.SEND .*com.google.android.youtube' && echo "OK gửi sang YouTube" || echo "LỖI gửi sang YouTube"
  adb logcat -d -s flutter:I | grep -a 'send:'
fi
adb shell am force-stop $P
go -a app.hienlab.hien.GO -d hien://go/import; snap 4_import
adb shell input keyevent BACK; sleep 1
adb logcat -d -s AndroidRuntime:E flutter:I | tail -5
