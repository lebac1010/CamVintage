import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/clip.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart' as app;
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/words.dart' show tr;
import 'package:integration_test/integration_test.dart';

/// The native side without any files from outside, so it runs on a bare iPhone simulator too:
/// flutter test integration_test/smoke_test.dart -d DEVICE
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('opens, develops a photo, writes a video and reads it back', (t) async {
    app.main();
    for (var i = 0; i < 200 && find.byType(app.Hub).evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final lib = t.element(find.byType(app.Hub)).library;
    expect(find.text(tr('Tiếp')), findsOneWidget);

    final dir = await Directory.systemTemp.createTemp('smoke');
    final r = ui.PictureRecorder();
    Canvas(r)
      ..drawRect(const Rect.fromLTWH(0, 0, 640, 360), Paint()..color = const Color(0xFF2060C0))
      ..drawRect(const Rect.fromLTWH(0, 0, 320, 360), Paint()..color = const Color(0xFFE0E0E0));
    final im = await r.endRecording().toImage(640, 360);
    final png = File('${dir.path}/a.png')..writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    final photo = await lib.add(png.path, edit: const Edit(film: 'via-he'));
    final print = (await lib.export(photo, side: 640))!;
    expect(print.lengthSync(), greaterThan(4000));

    // One second forward, then the same second backwards out of its own file.
    final still = Media(png.path, aspect: 640 / 360);
    final a = await Cutter().run(Board(ratio: 16 / 9, movie: true, scenes: [Scene(layers: [Layer(1, LayerKind.media, media: still, w: 1, h: 9 / 16)], seconds: 1)]), (s) => s, File('${dir.path}/a.mp4'), side: 640);
    final p = await Codecs.I.probe(a!.path);
    expect(p.size, const Size(640, 360));
    expect(p.seconds, closeTo(1, .1));
    final back = Media(a.path, clip: Cut(end: p.seconds, length: p.seconds, reverse: true), aspect: 640 / 360, edit: const Edit(film: 'neon'));
    final b = await Cutter().run(boardOf(back), (s) => s, File('${dir.path}/b.mp4'), side: 640);
    expect((await Codecs.I.probe(b!.path)).seconds, closeTo(1, .15));

    // Left half bright, right half blue: neither mirrored nor with its channels swapped.
    final id = await Codecs.I.open(a.path, 640);
    final f = await Codecs.I.frame(id, .5);
    final px = (await f.toByteData())!;
    int at(int x, int c) => px.getUint8((180 * f.width + x) * 4 + c);
    expect(at(80, 0), greaterThan(190));
    expect(at(560, 2), greaterThan(at(560, 0) + 80));
    await Codecs.I.close(id);
    await dir.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
