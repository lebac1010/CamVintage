"""Makes awkward files for integration_test/edge_test.dart: python tool/hostile.py build/hostile
ok_* must come in and go out again, bad_* must be refused politely. Needs Pillow, pillow-heif and imageio-ffmpeg.
Every ok picture shows red, green / blue, white when it is the right way up."""
import os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
import imageio_ffmpeg, pillow_heif
from PIL import Image

pillow_heif.register_heif_opener()
Image.MAX_IMAGE_PIXELS = None
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
F = imageio_ffmpeg.get_ffmpeg_exe()
p = lambda n: os.path.join(out, n)

def quad(w, h, mode='RGB'):
    s = Image.new('RGB', (2, 2)); s.putdata([(230, 20, 20), (20, 200, 20), (20, 20, 230), (240, 240, 240)])
    return s.resize((w, h), Image.NEAREST).convert(mode)

def exif(turn=1, date=None):
    e = Image.Exif(); e[0x0112] = turn
    if date: e[0x0132] = date; e.get_ifd(0x8769)[0x9003] = date
    return e

quad(12000, 9000).save(p('ok_108mp.jpg'), quality=60)
quad(16000, 900).save(p('ok_panorama.jpg'), quality=70)
quad(300, 5200).save(p('ok_scroll.png'))
quad(1, 1).save(p('ok_1x1.png')); quad(2, 1400).save(p('ok_thread.png'))
turned = {2: Image.FLIP_LEFT_RIGHT, 3: Image.ROTATE_180, 4: Image.FLIP_TOP_BOTTOM, 5: Image.TRANSPOSE, 6: Image.ROTATE_90, 7: Image.TRANSVERSE, 8: Image.ROTATE_270}
for t, op in turned.items(): quad(900, 600).transpose(op).save(p(f'ok_turn{t}.jpg'), exif=exif(t), quality=92)
quad(900, 600).save(p('ok_baddate.jpg'), exif=exif(1, '0000:00:00 00:00:00'))
quad(900, 600).save(p('ok_future.jpg'), exif=exif(1, '2099:13:41 99:99:99'))
quad(900, 600, 'CMYK').save(p('ok_cmyk.jpg'), quality=92)
quad(900, 600, 'L').save(p('ok_grey.jpg'))
quad(900, 600).save(p('ok_progressive.jpg'), progressive=True)
Image.new('I;16', (600, 400), 30000).save(p('ok_16bit.png'))
a = quad(900, 600, 'RGBA'); a.putalpha(Image.linear_gradient('L').resize((900, 600))); a.save(p('ok_glass.png'))
quad(300, 200, 'P').save(p('ok_moving.gif'), save_all=True, append_images=[Image.new('P', (300, 200), i) for i in range(5)])
quad(900, 600).save(p('ok_web.webp'), quality=90); quad(1200, 800).save(p('ok_iphone.HEIC'), quality=80)
quad(900, 600).save(p('ok_UPPER.JPG')); quad(900, 600).save(p('ok ảnh 🌸 (1).jpeg')); quad(900, 600).save(p('ok_noext'), 'JPEG')
quad(900, 600).save(p('ok_liar.png'), 'JPEG')
whole = open(p('ok_108mp.jpg'), 'rb').read()
open(p('bad_empty.jpg'), 'wb').close(); open(p('bad_text.jpg'), 'w').write('hello' * 500)
open(p('bad_head.jpg'), 'wb').write(whole[:300]); open(p('bad_raw.dng'), 'wb').write(whole[:5000])

SRC = "color=0xE61414:s={w}x{h}:r={r}:d={d}[a];color=0x14C814:s={w}x{h}:r={r}:d={d}[b];color=0x1414E6:s={w}x{h}:r={r}:d={d}[c];color=0xF0F0F0:s={w}x{h}:r={r}:d={d}[e];[a][b]hstack[t];[c][e]hstack[u];[t][u]vstack"
def film(name, w, h, d=2, r=30, v='-c:v libx264 -pix_fmt yuv420p', a='sine=frequency=440:sample_rate=44100', ac='-c:a aac', extra='', pre=''):
    c = [F, '-y', '-loglevel', 'error', '-f', 'lavfi', '-i', SRC.format(w=w // 2, h=h // 2, r=r, d=d)]
    if a: c += ['-f', 'lavfi', '-t', str(d), '-i', a]
    c += v.split() + (ac.split() if a else ['-an']) + extra.split() + [p(name)]
    q = subprocess.run(c, capture_output=True, text=True)
    if q.returncode: print('FAILED', name, q.stderr[-300:])

jobs = [
    dict(name='ok_plain.mp4', w=1280, h=720), dict(name='ok_silent.mp4', w=640, h=360, a=None),
    dict(name='ok_odd.mp4', w=428, h=242), dict(name='ok_tiny.mp4', w=96, h=64),
    dict(name='ok_flash.mp4', w=640, h=360, d=.1), dict(name='ok_oneframe.mp4', w=640, h=360, d=.034, a=None),
    dict(name='ok_60fps.mp4', w=1280, h=720, r=60), dict(name='ok_12fps.mp4', w=640, h=360, r=12),
    dict(name='ok_4k.mp4', w=3840, h=2160, d=1), dict(name='ok_portrait.mp4', w=720, h=1280),
    dict(name='ok_hevc.mp4', w=1280, h=720, v='-c:v libx265 -pix_fmt yuv420p -tag:v hvc1 -x265-params log-level=error'),
    dict(name='ok_hevc10.mp4', w=1280, h=720, v='-c:v libx265 -pix_fmt yuv420p10le -tag:v hvc1 -x265-params log-level=error'),
    dict(name='ok_hdr.mov', w=1280, h=720, v='-c:v libx265 -pix_fmt yuv420p10le -tag:v hvc1 -color_primaries bt2020 -color_trc arib-std-b67 -colorspace bt2020nc -x265-params log-level=error:colorprim=bt2020:transfer=arib-std-b67:colormatrix=bt2020nc'), # What an iPhone films by itself.
    dict(name='ok_ten_av1.mp4', w=640, h=360, v='-c:v libaom-av1 -cpu-used 8 -pix_fmt yuv420p10le'),
    dict(name='ok_ten_vp9.webm', w=640, h=360, v='-c:v libvpx-vp9 -profile:v 2 -pix_fmt yuv420p10le -b:v 1M', ac='-c:a libopus'),
    dict(name='ok_vp9.webm', w=640, h=360, v='-c:v libvpx-vp9 -b:v 1M', ac='-c:a libopus'),
    dict(name='ok_box.mkv', w=640, h=360), dict(name='ok_apple.mov', w=1280, h=720),
    dict(name='ok_mono8k.mp4', w=640, h=360, a='sine=frequency=300:sample_rate=8000', ac='-c:a aac -ac 1'),
    dict(name='ok_51.mp4', w=640, h=360, a='anoisesrc=r=48000,pan=5.1|c0=c0|c1=c0|c2=c0|c3=c0|c4=c0|c5=c0', ac='-c:a aac'),
    dict(name='ok_onekey.mp4', w=640, h=360, d=8, v='-c:v libx264 -pix_fmt yuv420p -g 9999 -bf 3'),
    dict(name='ok_long.mp4', w=320, h=180, d=1200, r=10, v='-c:v libx264 -pix_fmt yuv420p -preset ultrafast'),
    dict(name='ok_shortsound.mp4', w=640, h=360, a='sine=duration=0.5'),
    dict(name='ok_full.mp4', w=640, h=360, v='-vf scale=out_range=full -color_range pc -c:v libx264 -pix_fmt yuvj420p'),
]
with ThreadPoolExecutor(3) as x: list(x.map(lambda j: film(**j), jobs))
def ff(*c):
    q = subprocess.run([F, '-y', '-loglevel', 'error', *c], capture_output=True, text=True)
    if q.returncode: print('FAILED', c[-1], q.stderr[-300:])
# Same upright picture, stored sideways, the way phones do it.
for t, vf in ((90, 'transpose=1'), (180, 'hflip,vflip'), (270, 'transpose=2')):
    ff('-i', p('ok_plain.mp4'), '-vf', vf, '-c:a', 'copy', p('t.mp4')); ff('-display_rotation', str(t), '-i', p('t.mp4'), '-c', 'copy', p(f'ok_vturn{t}.mp4')); os.remove(p('t.mp4'))
ff('-f', 'lavfi', '-i', 'sine=duration=2', '-c:a', 'aac', p('bad_onlysound.mp4'))
whole = open(p('ok_plain.mp4'), 'rb').read()
open(p('bad_cut.mp4'), 'wb').write(whole[:len(whole) // 2]); open(p('bad_empty.mp4'), 'wb').close(); open(p('bad_text.mp4'), 'w').write('hello' * 900)
print(len(os.listdir(out)), 'files')
