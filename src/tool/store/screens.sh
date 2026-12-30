#!/bin/bash
# Photographs the real app at the size of every Store device, a few parts at a time.
# Use: tool/store/screens.sh <pictures> <out> [phone|pad|duo_out|duo_in ...]
cd "$(dirname "$0")/../.."; PICS=$1; OUT=$2; shift 2; [ $# -gt 0 ] || set -- phone pad duo_out duo_in
rm -rf build/store; mkdir -p build/store
for d in "$@"; do for n in ${PARTS:-camera table film leaks sealed video collage props}; do
  [ $n = props ] && [ $d != phone ] && continue
  echo "import '../../tool/store/screens_test.dart' as a; void main() { a.device = '$d'; a.only = '$n'; a.main(); }" > build/store/${d}_${n}_test.dart
done; done
flutter test -j 4 -r expanded --dart-define=PICS="$PICS" --dart-define=OUT="$OUT" build/store 2>&1
