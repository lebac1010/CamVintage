"""Trích mọi câu chữ tiếng Việt trong lib/. Chỗ chèn giá trị thành {}. In ra những câu bản dịch còn thiếu.
Dùng: python tool/chu.py            liệt kê tất cả
      python tool/chu.py lib/l10n/en.dart   liệt kê câu chưa dịch và câu thừa"""
import glob, re, sys

def strings(t):
    out = []; i = 0; n = len(t)
    def lit(i):
        q = t[i]; i += 1; s = ''
        while t[i] != q:
            c = t[i]
            if c == '\\': s += {'n': '\n'}.get(t[i + 1], t[i + 1]); i += 2
            elif c == '$':
                s += '{}'
                if t[i + 1] == '{':
                    d = 1; i += 2
                    while d:
                        if t[i] in "'\"": i = lit(i); continue
                        d += {'{': 1, '}': -1}.get(t[i], 0); i += 1
                else:
                    i += 1
                    while t[i].isalnum() or t[i] == '_': i += 1
            else: s += c; i += 1
        out.append(s); return i + 1
    while i < n:
        if t.startswith('//', i): i = t.find('\n', i) if '\n' in t[i:] else n
        elif t.startswith("'''", i):
            e = t.find("'''", i + 3); out += t[i + 3:e].split('\n\n'); i = e + 3
        elif t[i] in "'\"": i = lit(i)
        else: i += 1
    return out

VI = re.compile(r'[À-ỹđĐ]')
PLAIN = {'Video', 'Xong', 'Cam', 'Trung', 'Phim', 'In', 'Phai', 'Than', 'Sai', 'ISO', 'Lam'}
MORE = {'Karaoke', 'phim {}', 'Quay', 'Xoay', 'Khung {}', 'Song song', 'Khung treo', 'Phim 8 mm', 'Phim 16 mm', 'Phim 120', 'Phim {}', 'Phim {}, ISO {}. {}', 'Album RetroReel', '{} giây'}
def every():
    seen = {}
    for f in sorted(glob.glob('lib/**/*.dart', recursive=True)):
        if 'l10n' in f or f.endswith('words.dart'): continue
        for s in strings(open(f, encoding='utf8').read()):
            s = s.lstrip('~')
            if (VI.search(s) or s in PLAIN or s in MORE) and s not in seen: seen[s] = f.replace('\\', '/')
    return seen

if __name__ == '__main__':
    a = every()
    if len(sys.argv) > 1:
        have = set(re.findall(r"^  '((?:[^'\\]|\\.)*)':", open(sys.argv[1], encoding='utf8').read(), re.M))
        esc = lambda s: s.replace('\\', '\\\\').replace("'", "\\'").replace('\n', '\\n')
        want = {esc(s) for s in a}
        for s in sorted(want - have): print('THIẾU', s)
        for s in sorted(have - want): print('THỪA', s)
    else:
        f0 = None
        for s, f in a.items():
            if f != f0: print('#', f); f0 = f
            print(s.replace('\n', '\\n'))
