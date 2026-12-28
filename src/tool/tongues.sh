#!/bin/bash
# Walks every screen in the languages given, a few at a time: tool/tongues.sh ru ar ja
cd "$(dirname "$0")/.."; rm -rf build/tongues; mkdir -p build/tongues
for l in "$@"; do cat > build/tongues/${l}_test.dart <<D
import '../../test/harness.dart' as h;
import '../../test/screens_test.dart' as a;
import '../../test/tables_test.dart' as b;
void main() { h.tongue = '$l'; a.main(); b.main(); }
D
done
flutter test -j 3 -r expanded --dart-define=WIDE=${WIDE:-412} build/tongues 2>&1
