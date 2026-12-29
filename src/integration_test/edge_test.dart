import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart' show availableCameras;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/data/phone.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/clip.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart' as app;
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/camera.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/screens/viewer.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/words.dart' show tr;
import 'package:integration_test/integration_test.dart';

/// Everything that can go wrong on a real phone: awkward files, hurried fingers, work called off half way.
/// Files come from tool/hostile.py; tool/edge.sh and tool/edge_ios.sh put them on the phone. A failed check is noted and the rest goes on.
const box = String.fromEnvironment('BOX', defaultValue: '/data/user/0/app.hienlab.hien/files/e2e/edge');
const part = String.fromEnvironment('PART', defaultValue: 'all');
/// Only the files whose name holds one of these.
const only = String.fromEnvironment('ONLY');

/// The same files over and over: a room that keeps something back slows down.
const rounds = int.fromEnvironment('ROUNDS', defaultValue: 1);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  late Library lib;
  final failed = <String>[];
  var passed = 0;

  Future<void> wait(WidgetTester t, [int ms = 500]) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, String what, [int s = 30]) async {
    final end = DateTime.now().add(Duration(seconds: s));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) throw StateError('waited too long for $what');
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  /// Notes a failure, also one thrown while drawing, and goes on.
  Future<void> check(WidgetTester t, String name, Future<void> Function() f) async {
    final w = Stopwatch()..start();
    final drawn = <int>[];
    void frames(List<ui.FrameTiming> l) => drawn.addAll(l.map((x) => x.rasterDuration.inMilliseconds));
    WidgetsBinding.instance.addTimingsCallback(frames);
    Object? wrong;
    try {
      await f().timeout(const Duration(seconds: 150));
    } catch (e) {
      wrong = e;
    }
    await t.pump();
    WidgetsBinding.instance.removeTimingsCallback(frames);
    drawn.sort();
    // The middle and the slowest frame: a room that has grown heavy shows here first.
    final pace = drawn.isEmpty ? '' : ' (frames ${drawn.length}, ${drawn[drawn.length ~/ 2]} ms, worst ${drawn.last})';
    wrong ??= t.takeException();
    wrong == null ? passed++ : failed.add(name);
    debugPrint('EDGE ${wrong == null ? 'ok  ' : 'FAIL'} $name ${w.elapsedMilliseconds} ms$pace${wrong == null ? '' : ' :: ${'$wrong'.replaceAll('\n', ' ')}'}');
  }

  void must(bool ok, String why) => ok ? null : throw StateError(why);

  /// Colours of the four quarters, read the way they are seen: 'rgbw' when the picture is upright.
  Future<String> quarters(ui.Image im) async {
    final d = (await im.toByteData())!, w = im.width, h = im.height;
    String at(double x, double y) {
      final o = ((h * y).floor() * w + (w * x).floor()) * 4, r = d.getUint8(o), g = d.getUint8(o + 1), b = d.getUint8(o + 2);
      final top = math.max(r, math.max(g, b)), low = math.min(r, math.min(g, b));
      if (top < 60) return 'k';
      if (top - low < 60) return 'w';
      return top == r ? 'r' : (top == g ? 'g' : 'b');
    }

    return at(.25, .25) + at(.75, .25) + at(.25, .75) + at(.75, .75);
  }

  Future<ui.Image> firstFrame(String path, [double s = 0]) async {
    final id = await Codecs.I.open(path, 640);
    try {
      return await Codecs.I.frame(id, s);
    } finally {
      await Codecs.I.close(id);
    }
  }

  BuildContext hub(WidgetTester t) => t.element(find.byType(app.Hub, skipOffstage: false));
  Future<void> home(WidgetTester t) async {
    Navigator.of(hub(t)).popUntil((r) => r.isFirst);
    await wait(t);
  }

  Future<void> go(WidgetTester t, Widget w) async {
    Navigator.push(hub(t), Lift(w)).ignore();
    await wait(t, 900);
  }

  Finder said(String s) => find.bySemanticsLabel(tr(s));
  Future<void> tap(WidgetTester t, Finder f, [int ms = 500]) async {
    await until(t, () => f.evaluate().isNotEmpty, '$f', 12);
    await t.tap(f.first, warnIfMissed: false);
    await wait(t, ms);
  }

  int litter() => lib.root.listSync().length;

  int late(File f) => const ['108mp', 'panorama', 'scroll'].any(f.path.contains) ? 2 : (f.path.contains('_4k') ? 1 : 0);

  Future<void> files(WidgetTester t) async {
    const noColour = {'ok_grey.jpg', 'ok_16bit.png', 'ok_glass.png', 'ok_1x1.png', 'ok_thread.png'};
    final all = Directory(box).listSync().whereType<File>().toList()
      // The giants last: after one 8192 px picture the emulator draws every frame of any app some fifteen times slower.
      ..sort((a, b) => (late(a) - late(b)) * 2 + a.path.compareTo(b.path).sign);
    if (only != '') all.retainWhere((f) => only.split(',').any(f.path.contains));
    must(only != '' || all.length > 50, 'only ${all.length} files on the phone');
    for (final f in [for (var i = 0; i < rounds; i++) ...all]) {
      final n = f.uri.pathSegments.last, movie = Library.movies.contains(Library.extOf(n));
      if (n.startsWith('bad')) {
        await check(t, 'refuses $n', () async {
          final before = litter(), count = lib.photos.length;
          try {
            await lib.add(f.path);
          } on Unsupported catch (_) {
            await wait(t, 200);
            must(litter() <= before, 'left something behind');
            must(lib.photos.length == count, 'is on the light table');
            return;
          }
          throw StateError('was taken in');
        });
        continue;
      }
      await check(t, 'takes $n', () async {
        final Photo p;
        try {
          p = await lib.add(f.path);
        } on Unsupported catch (_) {
          // Not every phone can read ten-bit films; then the film has to be turned away cleanly.
          // Android itself reads HEIC and Apple's own .mov only since version 9.
          final old = Platform.operatingSystemVersion.contains(RegExp(r'\b[78]\.'));
          // iOS has never read these boxes, and AV1 only where the chip does.
          final foreign = Platform.isIOS && (n.endsWith('.webm') || n.endsWith('.mkv') || n.contains('av1'));
          if (!foreign && !n.contains('hevc10') && !n.contains('ten_') && !(old && (n.endsWith('HEIC') || n.endsWith('.mov')))) rethrow;
          debugPrint('EDGE note $n: this phone cannot read it (${Platform.operatingSystemVersion})');
          return;
        }
        File? out;
        try {
          must(p.kind == (movie ? Kind.video : Kind.photo), 'is a ${p.kind}');
          must(p.when.year > 1980 && p.when.isBefore(DateTime.now().add(const Duration(days: 2))), 'dated ${p.when}');
          final im = await lib.still(p, side: 400), q = await quarters(im);
          im.dispose();
          if (!noColour.contains(n)) must(q == 'rgbw', 'lies as $q');
          final whole = !movie || p.seconds < 60;
          out = await lib.export(whole ? p : p.copy(clip: p.clip!.copy(start: 1190, end: 1192)), side: movie ? 640 : 8192);
          must(out != null && out.lengthSync() > 300, 'nothing came out');
          if (movie) {
            final r = await Codecs.I.probe(out!.path), want = whole ? math.max(Scene.minSeconds, p.seconds) : 2.0;
            must((r.seconds - want).abs() < .25, '${r.seconds} s instead of $want');
            must((r.size.aspectRatio - p.source).abs() < .05, 'shape ${r.size} instead of ${p.source}');
            final f = await firstFrame(out.path, r.seconds / 2), q = await quarters(f);
            f.dispose();
            must(q == 'rgbw', 'the film lies as $q');
          } else {
            final pl = await Lab.I.open(out!.path, longSide: 9000), q = await quarters(pl.image);
            debugPrint('EDGE note $n came out ${pl.image.width}x${pl.image.height}');
            pl.dispose();
            if (!noColour.contains(n)) must(q == 'rgbw', 'the print lies as $q');
          }
        } finally {
          out?.delete().ignore();
          await lib.remove([p.id]);
        }
      });
    }
  }

  Future<void> cuts(WidgetTester t) async {
    final long = await lib.add('$box/ok_onekey.mp4'), quiet = await lib.add('$box/ok_silent.mp4');
    Future<Probe> run(Photo p) async {
      final f = await lib.export(p, side: 480);
      try {
        return await Codecs.I.probe(f!.path);
      } finally {
        f?.delete().ignore();
      }
    }

    final c = long.clip!;
    for (final (name, cut, want) in [
      ('backwards with one key frame', c.copy(start: 4, end: 7, reverse: true), 3.0),
      ('there and back', c.copy(start: 1, end: 2, bounce: true), 2.0),
      ('a quarter of the speed, melted', c.copy(start: 0, end: 1, paces: const [Pace(0, 1, .25)], smooth: true), 4.0),
      ('four times as fast', c.pace(0, 8, 4), 2.0),
      ('many speeds', c.pace(1, 2, .5).pace(3, 4, 2).pace(1.5, 3.5, 3), null),
      ('a sliver', c.copy(start: 3, end: 3.05), Scene.minSeconds),
      ('the very end', c.copy(start: 7.9, end: 8), Scene.minSeconds),
      ('loud', c.copy(end: 1, volume: 2), 1.0),
      ('muted', c.copy(end: 1, volume: 0), 1.0),
    ]) {
      await check(t, 'cut: $name', () async {
        final r = await run(long.copy(clip: cut)), w = want ?? cut.duration;
        must((r.seconds - w).abs() < .2, '${r.seconds} s instead of $w');
        must(r.sound == (cut.volume > 0), 'sound is ${r.sound}');
      });
    }
    await check(t, 'a silent film stays silent', () async => must(!(await run(quiet)).sound, 'has sound'));

    await check(t, 'called off half way leaves nothing', () async {
      final dir = Directory('${Directory.systemTemp.path}/hien_export')..createSync(recursive: true), before = dir.listSync().length;
      for (final when in [0.0, .05, .5, .97]) {
        final k = Cutter();
        final f = await lib.export(long, side: 480, cutter: k, onProgress: (v) => v >= when ? k.cancel() : null);
        must(f == null, 'gave a film at $when');
      }
      must(dir.listSync().length == before, 'left ${dir.listSync()}');
      must(!Directory.systemTemp.listSync().any((e) => e.path.contains('hien_cut')), 'left scratch work');
    });
    await check(t, 'three exports at once', () async {
      final r = await Future.wait([run(long.copy(clip: c.copy(end: 2))), run(quiet), run(long.copy(clip: c.copy(start: 5)))]);
      must((r[0].seconds - 2).abs() < .2 && (r[1].seconds - 2).abs() < .2 && (r[2].seconds - 3).abs() < .2, '${[for (final x in r) x.seconds]}');
    });
    await check(t, 'the source vanishes while it is being cut', () async {
      final p = await lib.add('$box/ok_plain.mp4');
      File(lib.pathOf(p.file)).deleteSync();
      Object? e;
      try {
        await lib.export(p, side: 480);
      } catch (x) {
        e = x;
      }
      must(e != null, 'nobody noticed');
      await lib.remove([p.id]);
    });
    await check(t, 'a board of five films with shapes and words', () async {
      final m = [for (final n in ['ok_vturn90.mp4', 'ok_60fps.mp4', 'ok_hevc.mp4', 'ok_portrait.mp4', 'ok_mono8k.mp4']) await lib.add('$box/$n')];
      final flat = Board.collage([for (final p in m) p.media]);
      var b = Board(movie: true, ratio: flat.ratio, scenes: flat.scenes);
      b = b.withScene(0, b.scenes.first.copy(seconds: 2, layers: [...b.scenes.first.layers, Layer(b.nextId, LayerKind.text, text: 'مرحبا 你好 🌸\nXin chào', w: .8, h: .2), Layer(b.nextId + 1, LayerKind.oval, w: .3, h: .3, opacity: .5, blend: 3)]));
      final p = await lib.addBoard(b), r = await run(p);
      must((r.seconds - 2).abs() < .2, '${r.seconds} s');
      must(r.sound, 'is silent');
      await lib.remove([p.id, for (final x in m) x.id]);
    });
    await lib.remove([long.id, quiet.id]);
  }

  /// Every look there is, at its weakest and strongest: something must be drawn, and all of it opaque.
  Future<void> looks(WidgetTester t) async {
    final pl = await Lab.I.open('$box/../photo1.jpg', longSide: 500);
    Future<void> look(String name, Edit e) async {
      final im = await Lab.I.render(pl, e, longSide: 160, date: DateTime(2024, 2, 29)), d = (await im.toByteData())!;
      var sum = 0, clear = 0, low = 255, high = 0;
      for (var i = 0; i < d.lengthInBytes; i += 4) {
        final v = d.getUint8(i + 1);
        sum += v;
        low = math.min(low, v);
        high = math.max(high, v);
        if (d.getUint8(i + 3) < 250) clear++;
      }
      im.dispose();
      must(clear == 0, '$name: $clear clear dots');
      must(high - low > 8, '$name: one flat colour, ${sum ~/ (d.lengthInBytes / 4)}');
    }

    await check(t, 'every film, bath, strength and warmth', () async {
      for (final f in films) {
        for (final (s, c, w) in [(1.0, 0.0, 0.0), (0.0, 1.0, 1.0), (1.0, -1.0, -1.0), (1.0, 1.0, 1.0)]) {
          await look('${f.id} $s $c $w', Edit(film: f.id, strength: s, character: c, warmth: w));
        }
      }
    });
    await check(t, 'every dial at both ends', () async {
      for (final v in Tool.values) {
        for (final x in {v.min, v.max}) {
          await look('${v.name} $x', Edit(film: 'xoai', values: {v: x}));
        }
      }
    });
    await check(t, 'every effect, leak and border', () async {
      for (final x in Fx.values) {
        for (final a in [0.0, 1.0]) {
          await look('${x.name} $a', Edit(fx: x, fxAmount: a));
        }
      }
      for (final x in Leak.values) {
        await look(x.name, Edit(leak: x, leakAmount: 1));
      }
      for (final x in Frame.values) {
        await look(x.name, Edit(film: 'than', frame: x, stamp: true, dust: 1, scratch: 1, burnEdge: 1));
      }
    });
    await check(t, 'a sliver of a crop, turned, mirrored and tilted', () async {
      for (var i = 0; i < 4; i++) {
        await look('turn $i', Edit(crop: const Rect.fromLTWH(.4, .4, .12, .1), turns: i, flip: i.isOdd, values: const {Tool.straighten: 1, Tool.skewX: -1, Tool.skewY: 1}));
      }
    });
    await check(t, 'a caption of 250 signs and one of every script', () async {
      await look('long', Edit(captions: [Caption('m' * 250, size: .2), const Caption('ไทย မြန်မာ हिन्दी 한국어 العربية', size: .1, angle: 1)]));
    });
    pl.dispose();
  }

  Future<void> hurry(WidgetTester t) async {
    for (final n in ['photo1.jpg', 'photo2.jpg', 'photo3.jpg']) {
      await lib.add('$box/../$n');
    }
    final film = await lib.add('$box/ok_onekey.mp4');
    await wait(t, 900);
    int cameras() => find.byType(CameraRoom, skipOffstage: false).evaluate().length;

    if ((await availableCameras()).isNotEmpty) {
    await check(t, 'two quick taps open one camera', () async {
      await until(t, () => said('Mở máy ảnh').evaluate().isNotEmpty, 'the shutter');
      await t.tap(said('Mở máy ảnh').first);
      await t.tap(said('Mở máy ảnh').first, warnIfMissed: false);
      await wait(t, 2500);
      must(cameras() == 1, '${cameras()} cameras');
      await home(t);
      await until(t, () => cameras() == 0, 'it to close');
    });
    await check(t, 'camera in and out ten times', () async {
      for (var i = 0; i < 10; i++) {
        Navigator.push(hub(t), Lift(const CameraRoom())).ignore();
        await wait(t, 150 + 130 * i);
        await home(t);
      }
      await go(t, const CameraRoom());
      await until(t, () => find.byType(Texture).evaluate().isNotEmpty, 'a picture in the finder', 25);
    });
    await check(t, 'shutter hammered', () async {
      await wait(t, 1500);
      final n = lib.photos.length;
      for (var i = 0; i < 6; i++) {
        await t.tap(said('Chụp').first, warnIfMissed: false);
        await t.pump(const Duration(milliseconds: 60));
      }
      await until(t, () => lib.photos.length > n, 'a photo', 30);
      await wait(t, 2500);
      debugPrint('EDGE note hammered: ${lib.photos.length - n} photos');
    });
    await check(t, 'modes and lenses in a hurry', () async {
      for (var i = 0; i < 4; i++) {
        for (final m in ['Video', 'Vòng lặp', 'Ảnh']) {
          final f = find.text(tr(m));
          if (f.evaluate().isNotEmpty) await t.tap(f.last, warnIfMissed: false);
          await wait(t, 90 * i + 40);
        }
        if (said('Đổi máy trước, sau').evaluate().isNotEmpty) await t.tap(said('Đổi máy trước, sau').first, warnIfMissed: false);
        await wait(t, 60);
      }
      await until(t, () => find.byType(Texture).evaluate().isNotEmpty, 'the picture to come back', 25);
      await wait(t, 1500);
      final n = lib.photos.length;
      await tap(t, said('Chụp'));
      await until(t, () => lib.photos.length > n, 'a photo afterwards', 30);
    });
    await check(t, 'record, stop at once, five times', () async {
      await tap(t, find.text(tr('Video')).last, 2500);
      for (var i = 0; i < 5; i++) {
        final n = lib.photos.length;
        await until(t, () => said('Quay').evaluate().isNotEmpty, 'the red button', 25);
        await t.tap(said('Quay').first, warnIfMissed: false);
        await wait(t, 120 * i);
        await until(t, () => said('Dừng quay').evaluate().isNotEmpty, 'recording to begin', 25);
        await t.tap(said('Dừng quay').first, warnIfMissed: false);
        await until(t, () => lib.photos.length > n, 'take ${i + 1}', 40);
        await wait(t, 400);
        must(lib.photos.first.seconds > .3, 'take of ${lib.photos.first.seconds} s');
      }
    });
    await home(t);
    } else {
      debugPrint('EDGE note no camera on this phone');
    }

    await check(t, 'editor opened and left twelve times', () async {
      final ids = [film.id, for (final p in lib.photos.where((p) => p.kind == Kind.photo).take(3)) p.id];
      for (var i = 0; i < 12; i++) {
        Navigator.push(hub(t), Lift(EditorRoom(ids[i % ids.length]))).ignore();
        await wait(t, 60 + 90 * i);
        await home(t);
      }
    });
    await check(t, 'sixty steps, all undone, all redone', () async {
      final p = lib.photos.firstWhere((p) => p.kind == Kind.photo);
      await go(t, EditorRoom(p.id));
      await wait(t, 900);
      await tap(t, said('Cắt'));
      for (final s in ['1:1', '3:2', '4:5', '2:3', '3:4', '1:1', '3:2']) {
        await tap(t, find.text(s), 120);
      }
      for (var i = 0; i < 9; i++) {
        await t.tap(said('Hoàn tác').first, warnIfMissed: false);
        await t.pump(const Duration(milliseconds: 16));
      }
      for (var i = 0; i < 9; i++) {
        await t.tap(said('Làm lại').first, warnIfMissed: false);
        await t.pump(const Duration(milliseconds: 16));
      }
      final done = find.text(tr('Xong'));
      await t.tap(done.first);
      await t.tap(done.first, warnIfMissed: false);
      await until(t, () => find.byType(EditorRoom).evaluate().isEmpty, 'the editor to close');
      must((lib.byId(p.id)!.aspect - 1.5).abs() < .03, 'shape ${lib.byId(p.id)!.aspect}');
    });
    await check(t, 'the picture goes away while it is being looked at', () async {
      final p = await lib.add('$box/../photo1.jpg');
      await go(t, Viewer(ids: [p.id, film.id], start: p.id));
      await lib.remove([p.id]);
      await wait(t, 900);
      must(find.text(tr('Tấm này đã bị xóa')).evaluate().isNotEmpty, 'does not say so');
      await home(t);
    });
    await check(t, 'a film whose file is gone', () async {
      final p = await lib.add('$box/ok_silent.mp4');
      File(lib.pathOf(p.file)).deleteSync();
      await go(t, Viewer(ids: [p.id], start: p.id));
      await wait(t, 1500);
      must(find.text(tr('Không phát được video này')).evaluate().isNotEmpty, 'the viewer says nothing');
      await home(t);
      await go(t, EditorRoom(p.id));
      await wait(t, 1500);
      must(find.text(tr('Không mở được tệp này')).evaluate().isNotEmpty, 'the editor says nothing');
      await home(t);
      await lib.remove([p.id]);
    });
    await check(t, 'scenes added, copied, removed and played', () async {
      final still = [for (final p in lib.photos.where((p) => p.kind == Kind.photo).take(3)) p.media];
      await go(t, BoardRoom(board: Board.slideshow([...still, film.media])));
      for (var i = 0; i < 6; i++) {
        await tap(t, said('Thêm cảnh'), 80);
      }
      await tap(t, said('Phát'), 2500);
      for (var i = 0; i < 6; i++) {
        await tap(t, said('Hoàn tác'), 60);
      }
      await tap(t, said('Phát'), 1500);
    });
    await home(t);
    await check(t, 'every tab, three rounds, no waiting', () async {
      for (var i = 0; i < 3; i++) {
        for (final n in ['Kệ phim', 'Đăng', 'Tôi', 'Bàn soi']) {
          await t.tap(said(n).last, warnIfMissed: false);
          await t.pump(const Duration(milliseconds: 40));
        }
      }
    });
    await check(t, 'a hundred changes saved at once', () async {
      final id = lib.photos.first.id, was = lib.photos.first.loved;
      for (var i = 0; i < 101; i++) {
        lib.love(id);
      }
      await lib.save();
      final again = Library(lib.root);
      await again.load();
      must(again.byId(id)!.loved != was, 'the last one is not on disk');
      must(again.photos.length == lib.photos.length, '${again.photos.length} instead of ${lib.photos.length}');
    });
    await check(t, 'the place answers or gives up', () async => debugPrint('EDGE note place ${await Phone.where().timeout(const Duration(seconds: 20))}'));
  }

  testWidgets('what can go wrong', (t) async {
    // iOS may switch accessibility on half way, and the framework's own handle would count as left behind by the test.
    t.platformDispatcher.semanticsEnabledTestValue = false;
    app.main();
    await until(t, () => find.byType(app.Hub).evaluate().isNotEmpty, 'the app');
    lib = hub(t).library;
    lib.prefs.tongue = 'en';
    lib.touch();
    await wait(t, 900);
    if (!lib.prefs.welcomed) {
      await tap(t, find.text(tr('Tiếp')));
      await tap(t, find.text(tr('Tiếp')));
      await tap(t, find.text(tr('Bật đèn đỏ')), 1500);
    }
    for (final (n, f) in [('looks', looks), ('cuts', cuts), ('hurry', hurry), ('files', files)]) {
      if (part == 'all' || part.split(',').contains(n)) await f(t);
    }
    debugPrint('EDGE-RESULT $passed passed, ${failed.length} failed ${failed.isEmpty ? '' : failed}');
    debugPrint('E2E-DONE');
    expect(failed, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 60)));
}
