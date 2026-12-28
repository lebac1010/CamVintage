"""Ghép bản dịch với chữ gốc: python tool/l10n.py en ban_dich.txt
Mỗi dòng dịch ứng với một dòng của `python tool/chu.py`, cùng thứ tự, giữ các dòng '# tệp'. Dòng '-' là không dịch."""
import re, subprocess, sys
def parts(t):
    out = {}; k = None
    for l in t.replace('\r', '').split('\n'):
        if l.startswith('# '): k = l; out[k] = []
        elif l.strip(): out[k].append(l)
    return out
lang, src = sys.argv[1:3]
a = parts(subprocess.run([sys.executable, 'tool/chu.py'], capture_output=True, encoding='utf8').stdout)
b = parts(open(src, encoding='utf8').read())
bad = 0
q = lambda s: "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"
o = f"/// Khóa là câu gốc. {{}} là chỗ của giá trị, [một|nhiều] chọn theo giá trị đầu tiên.\nconst {lang} = <String, String>{{\n"
for k in a:
    x, y = a[k], b.get(k, [])
    if len(x) != len(y):
        bad = 1; print('LỆCH', k, len(x), len(y)); continue
    o += f'  // {k[2:]}\n'
    for s, t in zip(x, y):
        if t == '-': continue
        if max([s.count('{}')] + [int(n) for n in re.findall(r'\{(\d)\}', t)]) != s.count('{}') or (s.count('{}') != len(re.findall(r'\{\d?\}', t))):
            bad = 1; print('SAI CHỖ TRỐNG', s, '|', t)
        o += f'  {q(s)}: {q(t)},\n'
if bad: sys.exit(1)
open(f'lib/l10n/{lang}.dart', 'w', encoding='utf8', newline='\n').write(o + '};\n')
print(lang, o.count("': '"), 'câu')
