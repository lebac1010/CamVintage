import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart' as app;
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:integration_test/integration_test.dart';

/// iOS: the app is left twice while a film is being made, then opened with a shared picture.
/// tool/leave_ios.sh does the leaving and the sharing when this says so.
const box = String.fromEnvironment('BOX', defaultValue: '/tmp/hien_leave');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('left, and opened from outside', (t) async {
    // iOS may switch accessibility on half way, and the framework's own handle would count as left behind by the test.
    t.platformDispatcher.semanticsEnabledTestValue = false;
    Future<void> until(bool Function() ok, String what, [int s = 40]) async {
      final end = DateTime.now().add(Duration(seconds: s));
      while (!ok()) {
        if (DateTime.now().isAfter(end)) fail('waited too long for $what');
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    app.main();
    await until(() => find.byType(app.Hub).evaluate().isNotEmpty, 'the app');
    final lib = t.element(find.byType(app.Hub)).library;
    lib.prefs.welcomed = true;
    lib.touch();
    final film = await lib.add('$box/clip.mp4');
    var told = 0, begun = 0, last = 0.0;
    final life = <AppLifecycleState>[];
    final ear = AppLifecycleListener(onStateChange: life.add);
    final out = await lib.export(film, side: 1280, onProgress: (v) {
      if (v < last) begun++;
      last = v;
      // Asks to be left at a quarter, and once more at half.
      if (told < 2 && v > .25 * (told + 1)) debugPrint('LEAVE-ME ${++told}');
    });
    ear.dispose();
    debugPrint('LEAVE-NOTE left ${life.where((s) => s == AppLifecycleState.hidden).length} state changes, begun again $begun times');
    expect(life.where((s) => s == AppLifecycleState.paused).length, 2);
    final p = await Codecs.I.probe(out!.path);
    expect(p.seconds, closeTo(film.seconds, .15));
    expect(p.sound, isTrue);
    out.copySync('$box/out.mp4');

    // The hub was built before the welcome was skipped above.
    // ignore: invalid_use_of_protected_member
    t.state(find.byType(app.Hub)).setState(() {});
    await t.pump(const Duration(seconds: 1));
    final n = lib.photos.length;
    debugPrint('SHARE-ME');
    await until(() => lib.photos.length == n + 1, 'the shared picture');
    expect(lib.photos.first.kind, Kind.photo);
    await until(() => find.byType(EditorRoom).evaluate().isNotEmpty, 'the editor with the shared picture');
    debugPrint('LEAVE-DONE');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
