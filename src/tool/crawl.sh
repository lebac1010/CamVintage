#!/bin/bash
# Presses every button of every room, three at a time: tool/crawl.sh [language]
cd "$(dirname "$0")/.."; rm -rf build/crawl; mkdir -p build/crawl; n=0
for r in "editor" "film editor,develop" "montage,post" "collage,shelf" "empty board,table" "publish,me" "viewer" "film page,camera"; do n=$((n+1)); cat > build/crawl/c${n}_test.dart <<D
import '../../test/harness.dart' as h;
import '../../test/crawl_test.dart' as a;
void main() { h.tongue = '${1:-en}'; a.only = '$r'; a.main(); }
D
done
flutter test -j 3 -r expanded build/crawl 2>&1
