#!/bin/bash
# Walks every screen on phones of other shapes, a few at a time: tool/shapes.sh [language]
# Name, width, height, and the strip the phone keeps along its right edge, in points. Pictures: build/shots/<name>_...
cd "$(dirname "$0")/.."; rm -rf build/shapes; mkdir -p build/shapes
while read -r n w h s; do cat > build/shapes/${n}_test.dart <<D
import '../../test/harness.dart' as h;
import '../../test/screens_test.dart' as a;
import '../../test/tables_test.dart' as b;
void main() { h.tongue = '${1:-en}'; h.shape = '${n}_'; h.wide = $w; h.tall = $h; h.side = $s; a.main(); b.main(); }
D
done <<L
se 375 667 0
promax 440 956 0
duo_folded 466 678 84
duo_open 669 951 0
duo_open_wide 951 669 84
ipad_mini 744 1133 0
ipad_mini_wide 1133 744 0
ipad_13 1032 1376 0
ipad_13_wide 1376 1032 0
ipad_slim 375 1133 0
L
flutter test -j 3 -r expanded build/shapes 2>&1
