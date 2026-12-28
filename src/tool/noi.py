"""Nối câu mới vào mọi bản dịch sau khi mã đổi câu chữ: python tool/noi.py chu_cu.txt cau_moi.tsv
chu_cu.txt là kết quả của tool/chu.py trước khi đổi. cau_moi.tsv: dòng đầu là 'vi<TAB>ar<TAB>de...', mỗi dòng sau là một câu."""
import subprocess, sys
old = [l for l in open(sys.argv[1], encoding='utf8').read().split('\n') if l]
new = [l for l in subprocess.run([sys.executable, 'tool/chu.py'], capture_output=True, encoding='utf8').stdout.split('\n') if l]
rows = [l.split('\t') for l in open(sys.argv[2], encoding='utf8').read().split('\n') if l]
for i, lang in enumerate(rows[0][1:], 1):
    f = f'tool/dich/{lang}.txt'
    t = [l for l in open(f, encoding='utf8').read().replace('\r', '').split('\n') if l]
    assert len(t) == len(old), (lang, len(t), len(old))
    d = {**dict(zip(old, t)), **{r[0]: r[i] for r in rows[1:]}}
    lack = [l for l in new if l not in d and not l.startswith('# ')]
    assert not lack, lack
    open(f, 'w', encoding='utf8', newline='\n').write('\n'.join(d.get(l, l) for l in new) + '\n')
    subprocess.run([sys.executable, 'tool/l10n.py', lang, f], check=True)
