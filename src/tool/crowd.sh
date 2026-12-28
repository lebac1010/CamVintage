#!/usr/bin/env bash
# A light table with thousands of pictures, on a device with a debug build installed: tool/crowd.sh <serial> [how many]
# Needs one picture already on the light table. Prints start time, memory before and after a long scroll, and any trouble.
set -u
export MSYS_NO_PATHCONV=1 PYTHONUTF8=1
S=$1; N=${2:-2000}; P=app.hienlab.hien; T=$(mktemp -d); W=$(cygpath -m "$T" 2> /dev/null || echo "$T")
adb() { command adb -s "$S" "$@" < /dev/null; }
D=files/hien
adb shell am force-stop $P
adb exec-out run-as $P cat $D/library.json > "$T/in.json"
python - "$W" "$N" <<'PY'
import json, sys, copy
d, n = sys.argv[1], int(sys.argv[2])
j = json.load(open(d + '/in.json', encoding='utf-8'))
base = [p for p in j['photos'] if not p.get('board')]
out = []
names = []
for i in range(n):
    b = base[i % len(base)]
    p = copy.deepcopy(b)
    p['id'] = f'9{i:06d}_{i}'
    p['at'] = b['at'] - i * 3600 * 1000 * 5
    names.append(f"thumb_{b['id']}_{b.get('rev', 0)}.png thumb_{p['id']}_{p.get('rev', 0)}.png")
    out.append(p)
j['photos'] = j['photos'] + out
j['prefs']['welcomed'] = True
json.dump(j, open(d + '/library.json', 'w', encoding='utf-8'), ensure_ascii=False)
open(d + '/copy.sh', 'w', newline='\n').write('cd files/hien\n' + '\n'.join('cp ' + x for x in names) + '\nls | wc -l\n')
PY
adb push "$W/library.json" /data/local/tmp/library.json > /dev/null; adb push "$W/copy.sh" /data/local/tmp/copy.sh > /dev/null
adb shell "chmod 644 /data/local/tmp/library.json /data/local/tmp/copy.sh; run-as $P sh /data/local/tmp/copy.sh; run-as $P cp /data/local/tmp/library.json $D/library.json; rm /data/local/tmp/library.json /data/local/tmp/copy.sh"
mem() { adb shell dumpsys meminfo $P | grep -E "TOTAL PSS" | awk '{print $3/1024 " MB"}'; }
adb logcat -c
adb shell am start -W -n $P/.MainActivity | grep -E "TotalTime|WaitTime"; sleep 8
echo "on the light table: $(mem)"
for i in $(seq 60); do adb shell input swipe 540 1900 540 500 60; done; sleep 2
echo "after sixty flings: $(mem)"
for i in $(seq 60); do adb shell input swipe 540 500 540 1900 60; done; sleep 2
echo "back at the top: $(mem)"
adb logcat -d -v raw -s flutter:I AndroidRuntime:E DEBUG:F | grep -vE "Impeller|VM service" | tail -5
