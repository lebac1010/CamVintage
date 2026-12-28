"""Chữ nằm ngoài Dart (xin quyền trên iOS, lối tắt của Android), sinh từ tool/dich/may/<ngôn ngữ>.txt: python tool/may.py"""
import glob, os, re
KEYS = ['NSCameraUsageDescription', 'NSMicrophoneUsageDescription', 'NSPhotoLibraryUsageDescription', 'NSPhotoLibraryAddUsageDescription', 'NSLocationWhenInUseUsageDescription', 'NSMotionUsageDescription', 'GO_CAMERA', 'GO_IMPORT', 'GO_POST']
IOS = {'zh': 'zh-Hans', 'pt': 'pt-BR'}  # Apple's names
DROID = {'en': 'values', 'id': 'values-in', 'vi': 'values-vi'}
langs = sorted(os.path.basename(f)[:-4] for f in glob.glob('tool/dich/may/*.txt'))
put = lambda p, t: (os.makedirs(os.path.dirname(p), exist_ok=True), open(p, 'w', encoding='utf8', newline='\n').write(t))
for l in langs:
    x = open(f'tool/dich/may/{l}.txt', encoding='utf8').read().strip().replace('\r', '').split('\n')
    assert len(x) == 10, (l, len(x))
    put(f'ios/Runner/{IOS.get(l, l)}.lproj/InfoPlist.strings', ''.join('"%s" = "%s";\n' % (k, v.replace('\\', '\\\\').replace('"', '\\"')) for k, v in zip(KEYS, x)))
    esc = lambda v: v.replace('&', '&amp;').replace('<', '&lt;').replace("'", "\\'").replace('"', '\\"')
    put(f'android/app/src/main/res/{DROID.get(l, "values-" + l)}/strings.xml', '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n' + ''.join(f'    <string name="{n}">{esc(v)}</string>\n' for n, v in zip(['go_camera', 'go_import', 'go_post', 'open_edit'], x[6:])) + '</resources>\n')
apple = [IOS.get(l, l) for l in langs]
p = 'ios/Runner/Info.plist'; t = open(p, encoding='utf8').read()
t = re.sub(r'(<key>CFBundleLocalizations</key>\n\t<array>\n).*?(\t</array>)', lambda m: m[1] + ''.join(f'\t\t<string>{a}</string>\n' for a in apple) + m[2], t, flags=re.S); put('./' + p, t)
p = 'ios/Runner.xcodeproj/project.pbxproj'; t = open(p, encoding='utf8').read()
rid = lambda i: 'E1E0A00000000000000001%02X' % i
rest = [a for a in apple if a != 'en']
t = re.sub(r'\t+E1E0A00000000000000001[0-9A-F]{2} /\*.*\n', '', t)
line = [l for l in t.split('\n') if 'path = en.lproj/InfoPlist.strings' in l][0]
name = lambda a: f'"{a}"' if '-' in a else a
t = t.replace(line, line + ''.join(f'\n\t\t{rid(i)} /* {a} */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = {name(a)}; path = {name(a + ".lproj/InfoPlist.strings")}; sourceTree = "<group>"; }};' for i, a in enumerate(rest)))
kid = '\t\t\t\tE1E0A000000000000000000F /* en */,\n'
assert t.count(kid) == 1
t = t.replace(kid, kid + ''.join(f'\t\t\t\t{rid(i)} /* {a} */,\n' for i, a in enumerate(rest)))
t = re.sub(r'(knownRegions = \(\n)(.*?)(\t+\);)', lambda m: m[1] + ''.join(f'\t\t\t\t{name(a)},\n' for a in ['en', 'Base', *rest]) + m[3], t, flags=re.S)
put('./' + p, t); print(len(langs), langs)
