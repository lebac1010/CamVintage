"""The photographs in the Store pictures, from Unsplash by way of picsum.photos: tool/store/photos.py <out folder>
None shows a face one could recognise: the licence does not promise that people agreed to be in an advertisement."""
import concurrent.futures as cf, io, json, sys, urllib.request
from PIL import Image
out = sys.argv[1]
# number: (author, where the crop stands from left to right, width over height)
PICS = {1011: ('Roberto Nickson', .5, .75), 65: ('Alexander Shustov', .42, .75), 859: ('Brennan Ehrhardt', .42, .75), 428: ('Thong Vo', .33, .75), 645: ('Thomas Lefebvre', .55, .75), 639: ('Ilya', .62, .75),
        669: ('Luke Pamer', .5, .75), 797: ('Gabriel Santiago', .40, .75), 660: ('Morgan Sessions', .52, .75), 548: ('Joshua Earle', .33, .75), 646: ('Morgan Sessions', .56, .75), 1072: ('Jamie Mink', .62, .75),
        408: ('Geoffrey Arduini', .5, .75), 845: ('Rafael Leao', .24, .5625)}
get = lambda u: urllib.request.urlopen(urllib.request.Request(u, headers={'User-Agent': 'Mozilla/5.0'}), timeout=80).read()
def one(n):
    _, cx, r = PICS[n]; a = json.loads(get(f'https://picsum.photos/id/{n}/info')); k = min(1, 3200 / max(a['width'], a['height']))
    im = Image.open(io.BytesIO(get(f"https://picsum.photos/id/{n}/{int(a['width'] * k)}/{int(a['height'] * k)}"))).convert('RGB'); w, h = im.size
    nw = min(w, h * r); nh = nw / r; x = max(0, min(w - nw, cx * w - nw / 2)); y = (h - nh) * .75
    im = im.crop((int(x), int(y), int(x + nw), int(y + nh)))
    if im.height > 2000 and r > .7: im = im.resize((1500, 2000), Image.LANCZOS)
    im.save(f'{out}/{n}.jpg', quality=94)
with cf.ThreadPoolExecutor(8) as ex: list(ex.map(one, PICS))
