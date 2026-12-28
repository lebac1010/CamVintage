import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/ui/scope.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart' as app;
import 'package:integration_test/integration_test.dart';

/// The same film written over and over: backwards, slowly, as it is. Shows codecs that fail now and then.
/// Needs clip.mp4 in files/e2e (tool/e2e.sh puts it there).
const box = '/data/user/0/app.hienlab.hien/files/e2e';
const rounds = int.fromEnvironment('ROUNDS', defaultValue: 5);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('film after film', (t) async {
    app.main();
    await t.pump(const Duration(seconds: 3));
    final lib = t.element(find.byType(app.Hub)).library;
    while (!File('$box/clip.mp4').existsSync()) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final plain = await lib.add('$box/clip.mp4');
    var bad = 0;
    for (var i = 0; i < rounds; i++) {
      for (final (name, cut) in [('reverse', plain.clip!.copy(reverse: true)), ('slow', plain.clip!.pace(1, 2, .5).copy(smooth: true)), ('plain', plain.clip!)]) {
        final w = Stopwatch()..start();
        Object? wrong;
        try {
          final out = await lib.export(plain.copy(clip: cut), side: 640);
          final p = await Codecs.I.probe(out!.path);
          if ((p.seconds - cut.duration).abs() > .3) wrong = 'length ${p.seconds}, not ${cut.duration}';
        } catch (e) {
          wrong = e;
        }
        if (wrong != null) bad++;
        debugPrint('SOAK ${wrong == null ? 'ok  ' : 'FAIL'} $i $name ${w.elapsedMilliseconds} ms ${wrong ?? ''}');
      }
    }
    debugPrint('SOAK-DONE bad $bad');
    expect(bad, 0);
  }, timeout: const Timeout(Duration(minutes: 20)));
}
