"""Hình cho trang Google Play, từ ảnh chụp ứng dụng thật (tool/e2e.sh để lại trong build/e2e/shots).
Play cần: biểu tượng 512x512, ảnh bìa 1024x500, ảnh chụp điện thoại không dài quá hai lần bề ngang.
Dùng: python tool/cua_hang.py        Kết quả: docs/phat_hanh/cua_hang/"""
import os
from PIL import Image, ImageDraw, ImageFont
here = os.path.dirname(os.path.abspath(__file__)); src = os.path.dirname(here)
out = os.path.join(src, '..', 'docs', 'phat_hanh', 'cua_hang'); shots = os.path.join(src, 'build', 'e2e', 'shots')
os.makedirs(out, exist_ok=True)
font = lambda w, s: ImageFont.truetype(os.path.join(src, 'assets', 'fonts', f'Manrope-{w}.ttf'), s)
INK, PAPER = (17, 3, 3), (246, 239, 230)

icon = Image.open(os.path.join(src, 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png')).convert('RGB')
icon.resize((512, 512), Image.LANCZOS).save(os.path.join(out, 'icon_512.png'))

# Ảnh bìa: đèn đỏ và cuộn phim cắt từ màn chào, chữ đặt lại cho khổ ngang.
w = Image.open(os.path.join(shots, '01_welcome.png')).convert('RGB').crop((0, 110, 1080, 1120))
w = w.resize((round(1080 * 500 / 1010), 500), Image.LANCZOS)
b = Image.new('RGB', (1024, 500), INK); b.paste(w, (1024 - w.width, 0))
fade = Image.linear_gradient('L').rotate(90).resize((230, 500))
b.paste(Image.new('RGB', (230, 500), INK), (1024 - w.width, 0), fade.transpose(Image.FLIP_LEFT_RIGHT) if fade.getpixel((0, 250)) < 128 else fade)
d = ImageDraw.Draw(b)
d.text((64, 142), 'RetroReel', font=font('SemiBold', 120), fill=PAPER)
d.multiline_text((70, 300), 'A darkroom that fits\nin your pocket', font=font('Medium', 34), fill=PAPER, spacing=8)
b.save(os.path.join(out, 'feature_1024x500.png'))

for i, (name, words) in enumerate([
        ('01_welcome', 'A darkroom\nin your pocket'),
        ('08_edit_film', 'Develop with\nreal film character'),
        ('09_edit_light', 'Fine control\nof light and color'),
        ('11_edit_fx', 'Tape, light leaks\nand date stamps'),
        ('19_shelf', 'A shelf of\nfilm stocks'),
        ('20_film_page', 'Every film has\nits own ways')], 1):
    c = Image.new('RGB', (1080, 1920), INK)
    ImageDraw.Draw(c).multiline_text((540, 90), words, font=font('SemiBold', 76), fill=PAPER, anchor='ma', align='center', spacing=10)
    # Không lấy thanh trạng thái và thanh điều hướng của máy.
    s = Image.open(os.path.join(shots, name + '.png')).convert('RGB').crop((0, 66, 1080, 2268))
    k = 1550 / s.height; s = s.resize((round(s.width * k), 1550), Image.LANCZOS)
    m = Image.new('L', s.size, 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, s.width - 1, s.height - 1), 44, fill=255)
    x = (1080 - s.width) // 2
    ImageDraw.Draw(c).rounded_rectangle((x - 5, 345, x + s.width + 4, 1904), 49, fill=(70, 34, 30))
    c.paste(s, (x, 350), m)
    c.save(os.path.join(out, f'phone_{i}.png'))
