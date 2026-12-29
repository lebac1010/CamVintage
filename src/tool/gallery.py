#!/usr/bin/env python3
"""One JPG of every screen with what was shown to be true about it: tool/gallery.py <folder of the run> <out.jpg> <subtitle>
The words come from the log of the test, so a screen that failed is shown as failed."""
import os, re, sys
from PIL import Image, ImageDraw, ImageFont

run, out, sub = sys.argv[1:4]
log = open(f'{run}/run.log', errors='replace').read()
good = [m.split('|') for m in re.findall(r'PROOF\|(.+)', log)]
bad = [m.split('|') for m in re.findall(r'PROOF-FAIL\|(.+)', log)]
assert 'PROOF-END' in log, 'the run did not reach its end'
F = 'assets/fonts/'
fonts = {n: os.path.join(F, n) for n in os.listdir(F) if n.endswith('.ttf')}
face = next(p for n, p in fonts.items() if n == "Manrope-Medium.ttf"); heavy = fonts["Manrope-SemiBold.ttf"]
def font(size, bold=False): return ImageFont.truetype(heavy if bold else face, size)

COLS, W, PAD, TEXT = 6, 640, 22, 104
H = round(W * 2007 / 2853)
rows = -(-len(good) // COLS)
im = Image.new('RGB', (COLS * (W + PAD) + PAD, 190 + rows * (H + TEXT + PAD) + PAD), '#140606')
d = ImageDraw.Draw(im)
d.text((PAD, 30), f'RetroReel trên iOS: {len(good)} màn hình, {len(good)} đạt, {len(bad)} hỏng', font=font(64, True), fill='#F4EFE7')
d.text((PAD, 118), sub, font=font(30), fill='#C9BDB0')
def wrap(t, f, w):
    lines, now = [], ''
    for x in t.split():
        if d.textlength(f'{now} {x}'.strip(), font=f) > w and now: lines.append(now); now = x
        else: now = f'{now} {x}'.strip()
    return lines + [now]
for i, (name, title, claim) in enumerate(good):
    x, y = PAD + i % COLS * (W + PAD), 190 + i // COLS * (H + TEXT + PAD)
    im.paste(Image.open(f'{run}/shots/{name}.png').convert('RGB').resize((W, H), Image.LANCZOS), (x, y))
    d.rectangle((x - 1, y - 1, x + W, y + H), outline='#4A3A34')
    d.text((x, y + H + 6), f'{i + 1}. {title}', font=font(25, True), fill='#F4EFE7')
    d.line([(x + W - 26, y + H + 22), (x + W - 18, y + H + 31), (x + W - 3, y + H + 11)], fill='#53C267', width=5)
    lines = wrap(claim, font(21), W)
    if len(lines) > 2: print('too long:', name)
    for k, l in enumerate(lines[:2]): d.text((x, y + H + 41 + k * 27), l, font=font(21), fill='#C9BDB0')
im.save(out, quality=88, optimize=True)
print(im.size, os.path.getsize(out) // 1024, 'KB', 'failed:', bad)
