"""Lays the photographed screens out as App Store pictures, with Chrome: tool/store/posters.py
In: build/store_art/shots (tool/store/screens.sh). Out: docs/phat_hanh/cua_hang/ios"""
import concurrent.futures as cf, os, subprocess, tempfile
from PIL import Image
here = os.path.dirname(os.path.abspath(__file__)); out = os.path.join(here, '../../../docs/phat_hanh/cua_hang/ios')
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
# Sizes from App Store Connect Help, December 2026.
SETS = {'phone63': ('iphone_6.3', 1206, 2622), 'phone': ('iphone_6.9', 1320, 2868), 'pad': ('ipad_13', 2064, 2752), 'duo_out': ('duo_outer', 1398, 2034), 'duo_in': ('duo_inner', 2007, 2853)}
jobs = [('page', d, i, w, h, f'{f}/{i + 1}.jpg') for d, (f, w, h) in SETS.items() for i in range(8)]
jobs += [('header', '', 0, 3840, 1646, 'header_3840x1646.png'), ('search', '', 0, 3840, 2560, 'search_results_3840x2560.jpg')]
def one(j):
    page, d, n, w, h, name = j; to = os.path.join(out, name); os.makedirs(os.path.dirname(to), exist_ok=True)
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as t:
        subprocess.run([CHROME, '--headless=new', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files', '--no-first-run', f'--user-data-dir={t}/p', f'--window-size={w},{h}', '--force-device-scale-factor=1',
                        '--virtual-time-budget=9000', f'--screenshot={t}/a.png', f'file://{here}/{page}.html?d={d}&n={n}'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=80)
        im = Image.open(f'{t}/a.png').convert('RGB')  # Apple takes no alpha channel.
    assert im.size == (w, h), (name, im.size)
    im.save(to, quality=93, subsampling=0, optimize=True)
    return name, im.size, os.path.getsize(to) // 1024
with cf.ThreadPoolExecutor(3) as ex:
    for r in ex.map(one, jobs): print(*r, 'KB')
