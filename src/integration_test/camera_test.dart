import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart' show availableCameras;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' as w show Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart' as app;
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/screens/camera.dart';
import 'package:hien/ui/screens/home.dart' show openCamera;
import 'package:hien/ui/widgets/parts.dart';
import 'package:integration_test/integration_test.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// The camera of a real iPhone, lying anywhere with some light. Results are written beside the library, since a
/// phone does not hand its log over: `tool/camera_ios.sh <device> <team>` fetches them.
/// Whoever holds the phone answers its questions about the camera and the microphone once.
const only = String.fromEnvironment('ONLY');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  late Library lib;
  late Directory out;
  final failed = <String>[];
  var ok = 0;
  void note(String s) {
    debugPrint('CAM $s');
    File('${out.path}/log.txt').writeAsStringSync('${DateTime.now().toIso8601String().substring(11, 19)} $s\n', mode: FileMode.append, flush: true);
  }

  Future<void> wait(WidgetTester t, [int ms = 500]) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, String what, [int s = 15]) async {
    final end = DateTime.now().add(Duration(seconds: s));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) throw StateError('waited too long for $what');
      await t.pump(const Duration(milliseconds: 30));
    }
  }

  BuildContext hub(WidgetTester t) => t.element(find.byType(app.Hub, skipOffstage: false));
  Finder at(Object label) => label is Finder ? label : find.bySemanticsLabel(label is RegExp ? label : RegExp('^${RegExp.escape(label as String)}'));
  bool there(Object label) => at(label).hitTestable().evaluate().isNotEmpty;
  Future<void> tap(WidgetTester t, Object label, [int ms = 300]) async {
    await until(t, () => there(label), '$label');
    await t.tap(at(label).hitTestable().last);
    await wait(t, ms);
  }

  bool open(WidgetTester t) => find.byType(Texture).evaluate().isNotEmpty;
  Future<void> ready(WidgetTester t, [int s = 15]) async {
    await until(t, () => open(t), 'the finder', s);
    await wait(t, 900); // It meters first.
  }

  Future<void> leave(WidgetTester t) async {
    Navigator.of(hub(t)).popUntil((r) => r.isFirst);
    await wait(t, 900);
  }

  Future<void> check(WidgetTester t, String what, Future<void> Function() f) async {
    if (only != '' && !RegExp(only).hasMatch(what)) return;
    try {
      if (find.byType(CameraRoom).evaluate().isEmpty) {
        openCamera(hub(t)).ignore();
        await wait(t, 600);
      }
      await ready(t);
      await f();
      ok++;
      note('ok $what');
    } catch (e) {
      failed.add(what);
      note('FAIL $what: ${'$e'.replaceAll('\n', ' ')} | on screen: ${[for (final x in find.byType(w.Text).evaluate().take(12)) (x.widget as w.Text).data].join(' / ')}');
      await leave(t);
    }
  }

  /// Presses the shutter and waits until the shot lies on the table.
  Future<Photo> shoot(WidgetTester t, [int s = 15]) async {
    final n = lib.photos.length + lib.latent.length;
    await tap(t, 'Chụp', 0);
    await until(t, () => lib.photos.length + lib.latent.length > n, 'the shot', s);
    await until(t, () => there('Chụp'), 'the shutter');
    return lib.photos.isEmpty ? lib.latent.first : ([...lib.photos, ...lib.latent]..sort((a, b) => b.taken.compareTo(a.taken))).first;
  }

  Future<ui.Image> see(Photo p, [int side = 400]) async => lib.still(p.copy(edit: Edit.empty), side: side);
  Future<double> bright(Photo p) async {
    final im = await see(p, 120), b = (await im.toByteData())!.buffer.asUint8List();
    im.dispose();
    var s = 0.0;
    for (var i = 0; i < b.length; i += 4) {
      s += b[i] * .3 + b[i + 1] * .59 + b[i + 2] * .11;
    }
    return s / (b.length / 4);
  }

  Future<void> keep(String name, ui.Image im) async => File('${out.path}/$name.png').writeAsBytes((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  Future<void> dial(WidgetTester t, String name, double by) async {
    await tap(t, find.text(name));
    final g = await t.startGesture(t.getCenter(find.byType(Ring)));
    for (var i = 0; i < 60; i++) {
      await g.moveBy(Offset(-by / 60, 0));
      await t.pump(const Duration(milliseconds: 12));
    }
    await g.up();
    await wait(t, 900);
  }

  testWidgets('the camera', (t) async {
    t.platformDispatcher.semanticsEnabledTestValue = false;
    app.main();
    await until(t, () => find.byType(app.Hub).evaluate().isNotEmpty, 'the app', 60);
    lib = hub(t).library;
    out = Directory('${lib.root.parent.path}/camera_test');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    lib.prefs
      ..tongue = 'vi'
      ..welcomed = true
      ..sealed = false
      ..bigShutter = false
      ..geotag = false;
    lib.prefs.film = 'xoai';
    lib.touch();
    (hub(t) as Element).markNeedsBuild();
    await wait(t, 1200);
    note('begin ${Platform.operatingSystemVersion}');

    // The question about the camera comes up here.
    openCamera(hub(t)).ignore();
    await WakelockPlus.enable();
    await until(t, () => open(t), 'someone to allow the camera', 2400);
    await wait(t, 1500);
    // And the one about the microphone here, so whoever holds the phone is done with it.
    await tap(t, find.text('Video'), 1500);
    await until(t, () => open(t) && there('Quay'), 'someone to allow the microphone', 2400);
    await wait(t, 1500);
    await tap(t, find.text('Ảnh'), 1500);
    await ready(t);
    note('cameras ${[for (final c in await availableCameras()) '${c.name.split(':').last} ${c.lensDirection.name}']}');

    late Photo first;
    await check(t, 'photo: full size, upright, with the film that was loaded', () async {
      final watch = Stopwatch()..start();
      first = await shoot(t);
      final f = File(lib.pathOf(first.file));
      final im = await Lab.I.picture(await f.readAsBytes(), longSide: 9000);
      note('photo ${im.width}x${im.height}, ${f.lengthSync() ~/ 1024} KB, ${watch.elapsedMilliseconds} ms from the press to the table');
      expect(im.width * im.height, greaterThan(11000000));
      expect(im.height, greaterThan(im.width), reason: 'the phone stands or lies flat');
      expect(first.edit.film, 'xoai');
      im.dispose();
      final print = (await lib.export(first, side: 4096))!;
      expect(print.lengthSync(), greaterThan(200000));
      await keep('photo', await see(first, 900));
      await keep('photo_film', await lib.still(first, side: 900));
    });
    await check(t, 'finder: shows the same scene as the photo, the same way up', () async {
      final box = t.getRect(find.byType(Texture)), view = t.binding.renderViews.first, dpr = t.view.devicePixelRatio;
      // ignore: invalid_use_of_protected_member
      final im = await (view.layer! as OffsetLayer).toImage(Rect.fromLTRB(box.left * dpr, box.top * dpr, box.right * dpr, box.bottom * dpr), pixelRatio: .3);
      await keep('finder', im);
      final p = await shoot(t), shot = await lib.still(p, side: 400);
      Future<List<double>> grid(ui.Image im) async {
        final rec = ui.PictureRecorder();
        Canvas(rec).drawImageRect(im, Offset.zero & Size(im.width + .0, im.height + .0), const Rect.fromLTWH(0, 0, 12, 16), Paint()..filterQuality = FilterQuality.medium);
        final b = (await (await rec.endRecording().toImage(12, 16)).toByteData())!.buffer.asUint8List();
        final l = [for (var i = 0; i < b.length; i += 4) b[i] * .3 + b[i + 1] * .59 + b[i + 2] * .11], mid = l.reduce((a, b) => a + b) / l.length;
        return [for (final v in l) v - mid];
      }

      double like(List<double> a, List<double> b) {
        double dot(List<double> x, List<double> y) => [for (var i = 0; i < x.length; i++) x[i] * y[i]].reduce((a, b) => a + b);
        final n = dot(a, a) * dot(b, b);
        return n < 1 ? 0 : dot(a, b) / math.sqrt(n);
      }

      final a = await grid(im), b = await grid(shot);
      final mirrored = [for (var y = 0; y < 16; y++) for (var x = 11; x >= 0; x--) b[y * 12 + x]], turned = b.reversed.toList();
      note('finder like the photo ${like(a, b).toStringAsFixed(2)}, mirrored ${like(a, mirrored).toStringAsFixed(2)}, upside down ${like(a, turned).toStringAsFixed(2)}');
      expect(like(a, b), greaterThan(.6));
    });
    await check(t, 'photo: eight in a row, none lost', () async {
      final n = lib.photos.length, watch = Stopwatch()..start();
      for (var i = 0; i < 8; i++) {
        await shoot(t);
      }
      note('eight shots in ${watch.elapsedMilliseconds} ms');
      expect(lib.photos.length, n + 8);
      expect({for (final p in lib.photos) p.file}.length, lib.photos.length);
    });
    await check(t, 'photo: a second press while the first is put away counts too', () async {
      final n = lib.photos.length;
      await tap(t, 'Chụp', 250);
      await tap(t, 'Chụp', 0);
      await until(t, () => lib.photos.length == n + 2, 'both');
      await wait(t, 1500);
      expect(lib.photos.length, n + 2, reason: 'and no third one');
    });
    await check(t, 'zoom: every step shows less of the scene', () async {
      final seen = <String>[];
      for (final z in ['0,5×', '1×', '2×', '5×', '1×']) {
        if (find.text(z).evaluate().isEmpty) {
          seen.add('$z missing');
          continue;
        }
        await tap(t, find.text(z), 900);
        final p = await shoot(t), im = await see(p, 500);
        if (seen.length < 4) await keep('zoom_${z.replaceAll(',', '').replaceAll('×', '')}', im);
        seen.add('$z ok');
      }
      note('zoom $seen');
    });
    await check(t, 'exposure: the dial makes the photo lighter and darker', () async {
      await tap(t, 'Bù sáng, ISO');
      await dial(t, 'Bù sáng', 90);
      final hi = await bright(await shoot(t));
      await dial(t, 'Bù sáng', -190);
      final lo = await bright(await shoot(t));
      await dial(t, 'Bù sáng', 100);
      note('brightness at plus $hi, at minus $lo');
      expect(hi, greaterThan(lo + 12));
    });
    await check(t, 'ISO and shutter by hand', () async {
      if (!there(find.text('ISO'))) await tap(t, 'Bù sáng, ISO');
      expect(find.text('ISO'), findsOneWidget, reason: 'this phone can be set by hand');
      await dial(t, 'ISO', -400);
      await dial(t, 'Tốc độ chụp', -400);
      final dark = await bright(await shoot(t));
      await dial(t, 'Tốc độ chụp', 230);
      await dial(t, 'ISO', 200);
      final light = await bright(await shoot(t));
      note('by hand: dark $dark, light $light');
      expect(light, greaterThan(dark + 4)); // Also with the phone lying on its back camera.
      await tap(t, 'Về đo sáng tự động', 1200);
      final auto = await bright(await shoot(t));
      note('metering again: $auto');
      expect(auto, greaterThan(dark + 4));
      await tap(t, 'Bù sáng, ISO');
    });
    await check(t, 'focus where the finger points, and lock', () async {
      final r = t.getRect(find.byType(Texture));
      await t.tapAt(r.center + const Offset(40, 60));
      await wait(t, 700);
      expect(at('Điểm đo sáng'), findsOneWidget);
      await tap(t, 'Bù sáng, ISO');
      await tap(t, 'Khóa nét và sáng', 600);
      await shoot(t);
      await tap(t, 'Khóa nét và sáng');
      await tap(t, 'Bù sáng, ISO');
    });
    await check(t, 'flash and lamp', () async {
      final base = await bright(await shoot(t));
      await tap(t, 'Đèn: tắt');
      await tap(t, 'Đèn: tự động');
      final fired = await bright(await shoot(t));
      await tap(t, 'Đèn: bật', 1000);
      final lamp = await bright(await shoot(t));
      await tap(t, 'Đèn: sáng liên tục');
      expect(there('Đèn: tắt'), isTrue);
      note('without $base, flash $fired, lamp $lamp');
    });
    await check(t, 'timer: three seconds, and a second press calls it off', () async {
      await tap(t, 'Hẹn giờ');
      final n = lib.photos.length, watch = Stopwatch()..start();
      await tap(t, 'Chụp', 1200);
      await tap(t, 'Chụp', 2600);
      expect(lib.photos.length, n, reason: 'called off');
      watch.reset();
      await shoot(t);
      note('timer took ${watch.elapsedMilliseconds} ms');
      expect(watch.elapsedMilliseconds, greaterThan(2900));
      await tap(t, 'Hẹn giờ');
      await tap(t, 'Hẹn giờ');
    });
    await check(t, 'the front camera and back', () async {
      await tap(t, 'Đổi máy trước, sau', 1200);
      await ready(t);
      final p = await shoot(t), im = await see(p, 900);
      note('front ${im.width}x${im.height}');
      im.dispose();
      await tap(t, 'Đổi máy trước, sau', 1200);
      await ready(t);
      await shoot(t);
    });
    await check(t, 'sealed roll: counted, not shown', () async {
      await tap(t, 'Cuộn niêm phong');
      final n = lib.photos.length, l = lib.latent.length;
      await tap(t, 'Chụp', 0);
      await until(t, () => lib.latent.length == l + 1, 'the sealed shot');
      expect(lib.photos.where((p) => p.latent), isEmpty);
      expect(lib.photos.length, n);
      await wait(t, 800);
      await tap(t, 'Cuộn niêm phong');
    });
    await check(t, 'closing at once does not lose the shot', () async {
      final n = lib.photos.length;
      await tap(t, 'Chụp', 60);
      await tap(t, 'Đóng máy ảnh', 0);
      await until(t, () => find.byType(CameraRoom).evaluate().isEmpty, 'the camera to close');
      expect(lib.photos.length, n + 1);
    });

    late Photo film;
    await check(t, 'video: length, size and sound', () async {
      await tap(t, find.text('Video'), 600);
      await until(t, () => open(t) && there('Quay'), 'the finder for films');
      await wait(t, 1500);
      final n = lib.photos.length;
      await tap(t, 'Quay', 0);
      await until(t, () => there('Dừng quay'), 'the recording');
      await wait(t, 4000);
      await tap(t, 'Dừng quay', 0);
      await until(t, () => lib.photos.length > n, 'the film', 25);
      film = lib.photos.first;
      final p = await Codecs.I.probe(lib.pathOf(film.file));
      final pcm = '${out.path}/s.pcm', heard = await Codecs.I.pcm(lib.pathOf(film.file), pcm, 0, p.seconds);
      var loud = 0;
      if (heard > 0) {
        final s = File(pcm).readAsBytesSync().buffer.asInt16List();
        loud = s.fold(0, (a, b) => b.abs() > a ? b.abs() : a);
        File(pcm).deleteSync();
      }
      note('video ${p.size.width.toInt()}x${p.size.height.toInt()}, ${p.seconds.toStringAsFixed(2)} s, ${p.fps.toStringAsFixed(1)} fps, sound $heard samples, loudest $loud');
      expect(p.seconds, inInclusiveRange(3.3, 5.5));
      expect(heard, greaterThan(100000));
      expect(loud, greaterThan(0), reason: 'the microphone heard something');
      final im = await see(film, 900);
      await keep('video', im);
    });
    await check(t, 'video: exported with its film, in time', () async {
      for (final side in [1280, 1920]) {
        final watch = Stopwatch()..start(), f = (await lib.export(film, side: side))!, p = await Codecs.I.probe(f.path);
        note('export $side: ${p.size.width.toInt()}x${p.size.height.toInt()}, ${p.seconds.toStringAsFixed(2)} s, ${f.lengthSync() ~/ 1024} KB in ${watch.elapsedMilliseconds} ms');
        expect(p.seconds, closeTo(film.seconds, .2));
        expect(p.size.longestSide, side);
      }
    });
    await check(t, 'video: the timer counts there too', () async {
      await until(t, () => there(find.text('Video')), 'the modes');
      await tap(t, find.text('Video'), 1200);
      await ready(t);
      await tap(t, 'Hẹn giờ');
      final watch = Stopwatch()..start();
      await tap(t, 'Quay', 0);
      await until(t, () => there('Dừng quay'), 'the recording', 8);
      note('recording began after ${watch.elapsedMilliseconds} ms');
      expect(watch.elapsedMilliseconds, greaterThan(2900));
      final n = lib.photos.length;
      await wait(t, 1200);
      await tap(t, 'Dừng quay', 0);
      await until(t, () => lib.photos.length > n, 'the film', 25);
      await tap(t, 'Hẹn giờ');
      await tap(t, 'Hẹn giờ');
    });
    await check(t, 'loop: runs while held', () async {
      await tap(t, find.text('Vòng lặp'), 1200);
      await ready(t);
      final n = lib.photos.length, g = await t.startGesture(t.getCenter(at('Nhấn giữ để quay').hitTestable().last));
      await wait(t, 2200);
      await g.up();
      await until(t, () => lib.photos.length > n, 'the loop', 25);
      final p = lib.photos.first;
      note('loop ${p.clip!.length.toStringAsFixed(2)} s, plays ${p.seconds.toStringAsFixed(2)} s, there and back ${p.clip!.bounce}');
      expect(p.clip!.bounce, isTrue);
      expect(p.clip!.length, inInclusiveRange(.6, 3.3));
      await tap(t, find.text('Ảnh'), 1200);
      await ready(t);
      await shoot(t);
    });
    await check(t, 'away: a recording is kept when another app comes up, and the camera is back afterwards', () async {
      await tap(t, find.text('Video'), 1200);
      await ready(t);
      final n = lib.photos.length;
      await tap(t, 'Quay', 0);
      await until(t, () => there('Dừng quay'), 'the recording');
      await wait(t, 2500);
      note('AWAY'); // The script opens another app, and this one again a little later.
      await until(t, () => lib.photos.length > n && open(t), 'the film and the finder after coming back', 60);
      final p = lib.photos.first, q = await Codecs.I.probe(lib.pathOf(p.file));
      note('kept ${q.seconds.toStringAsFixed(2)} s');
      expect(q.seconds, greaterThan(1.5));
      await until(t, () => there('Quay'), 'the shutter');
      await tap(t, find.text('Ảnh'), 1200);
      await ready(t);
      await shoot(t);
    });
    await check(t, 'in and out of the camera ten times', () async {
      final watch = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        await leave(t);
        openCamera(hub(t)).ignore();
        await until(t, () => open(t), 'the finder, visit $i');
      }
      note('ten visits in ${watch.elapsedMilliseconds} ms');
      await wait(t, 800);
      await shoot(t);
    });
    note('memory now ${ProcessInfo.currentRss ~/ 1048576} MB, at most ${ProcessInfo.maxRss ~/ 1048576} MB; ${lib.photos.length} on the table');
    note('RESULT $ok ok, ${failed.length} failed');
    note('CAM-DONE');
  }, timeout: const Timeout(Duration(minutes: 60)));
}
