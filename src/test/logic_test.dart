import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/clip.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/prompts.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:hien/ui/player.dart';
import 'package:hien/ui/widgets/parts.dart' show heldAs, markAfter, onScreen;

import 'fake_codecs.dart';
import 'package:hien/ui/words.dart' show hashtag;
import 'kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeCodecs codecs;
  late Directory dir;
  setUpAll(() async {
    await loadFonts();
    await Lab.load();
  });
  setUp(() async {
    Codecs.I = codecs = FakeCodecs();
    dir = await Directory.systemTemp.createTemp('hien_logic');
  });
  tearDown(() => dir.delete(recursive: true));

  group('time', () {
    test('pieces, speed and trim', () {
      final c = Cut(start: 1, end: 5, length: 6).pace(2, 3, .5).pace(4, 6, 2);
      expect([for (final p in c.pieces) p.toJson()], [[1, 2, 1], [2, 3, .5], [3, 4, 1], [4, 5, 2]]);
      expect(c.duration, closeTo(1 + 2 + 1 + .5, 1e-9));
      expect(c.sourceAt(0), 1);
      expect(c.sourceAt(2), closeTo(2.5, 1e-9));
      expect(c.sourceAt(99), 5);
      for (final s in [1.0, 1.7, 2.4, 3.3, 4.9]) {
        expect(c.sourceAt(c.outputAt(s)), closeTo(s, 1e-9));
      }
    });
    test('pace replaces what it covers', () {
      final c = Cut(end: 10, length: 10).pace(0, 10, 2).pace(4, 6, .1).pace(4.5, 5.5, 1);
      expect([for (final p in c.paces) p.toJson()], [[0, 4, 2], [4, 4.5, .1], [5.5, 6, .1], [6, 10, 2]]);
    });
    test('dropping one step keeps the later ones', () {
      final a = Cut(end: 10, length: 10), trimmed = a.copy(start: 2, end: 8), now = trimmed.copy(reverse: true).pace(3, 4, 2), back = now.without(a, trimmed);
      expect((back.start, back.end, back.reverse, back.paces.length), (0.0, 10.0, true, 1));
      expect(now.without(trimmed, trimmed.copy(reverse: true)).reverse, isFalse);
      final one = a.pace(1, 2, 4), two = one.pace(5, 6, .5), left = two.without(a, one);
      expect([for (final p in left.paces) (p.from, p.speed)], [(5.0, .5)]);
      expect(two.copy(volume: .3).without(a, a.copy(volume: .5)).volume, .3);
    });
    test('a mirror and a quarter turn show the same picture, turned', () {
      const src = Size(300, 200);
      final e = Edit(crop: const Rect.fromLTWH(.1, .2, .5, .6), values: const {Tool.straighten: .3, Tool.skewX: .4, Tool.skewY: -.2});
      for (final x in [e, e.copy(flip: true), e.copy(turns: 1), e.copy(turns: 3, flip: true)]) {
        final m = x.mirrored(), t = x.turned();
        for (final p in const [Offset(0, 0), Offset(.3, .8), Offset(1, .4)]) {
          final was = x.toSource(p, src);
          expect((m.toSource(Offset(1 - p.dx, p.dy), src) - was).distance, lessThan(1e-9));
          expect((t.toSource(Offset(1 - p.dy, p.dx), src) - was).distance, lessThan(1e-9));
        }
      }
    });
    test('taking one step out leaves what came after', () {
      Caption cap(String t) => Caption(t);
      Stroke st(double x) => Stroke([Offset(x, x)], .05, false);
      const none = Edit.empty;
      final one = none.copy(strokes: [st(.1)]), three = none.copy(strokes: [st(.1), st(.2), st(.3)]);
      expect([for (final s in three.without(none, one).strokes) s.points.first.dx], [.2, .3]);
      final a = none.copy(captions: [cap('a')]), b = none.copy(captions: [cap('a'), cap('b')]);
      expect([for (final c in b.without(none, a).captions) c.text], ['b']);
      expect([for (final c in none.copy(captions: [cap('a2'), cap('b')]).without(none, a, caption: 0).captions) c.text], ['b'], reason: 'changed since');
      expect(none.copy(strokes: [st(.2)]).without(none, one).strokes.length, 1, reason: 'already gone, the other stays');
      expect([for (final c in none.without(a, none).captions) c.text], ['a'], reason: 'taken away, and back');
      expect(a.without(a, none).captions.length, 1, reason: 'back already');
      expect(const Edit(film: 'neon').without(none, const Edit(film: 'xoai')).film, 'neon');
      // Turned, then cut: without the turn the same part of the picture stays.
      const src = Size(300, 200);
      for (final (first, then) in <(Edit Function(Edit), Edit Function(Edit))>[
        ((e) => e.turned(), (e) => e),
        ((e) => e.mirrored(), (e) => e.turned()),
        ((e) => e.turned(), (e) => e.mirrored()),
        ((e) => e.turned(), (e) => e.turned()),
      ]) {
        final b = first(none), now = then(b).copy(crop: const Rect.fromLTWH(.1, .2, .5, .3)), out = now.without(none, b), only = then(none);
        expect((out.turns, out.flip), (only.turns, only.flip));
        Rect part(Edit e) => Rect.fromPoints(e.toSource(Offset.zero, src), e.toSource(const Offset(1, 1), src));
        final x = part(now), y = part(out);
        expect((x.topLeft - y.topLeft).distance + (x.bottomRight - y.bottomRight).distance, lessThan(1e-6));
      }
    });
    test('reverse and bounce', () {
      final r = Cut(end: 4, length: 4, reverse: true);
      expect([r.sourceAt(0), r.sourceAt(1), r.sourceAt(4)], [4, 3, 0]);
      expect(r.outputAt(3), 1);
      final b = Cut(end: 4, length: 4, bounce: true);
      expect(b.duration, 8);
      expect([b.sourceAt(3), b.sourceAt(5), b.sourceAt(8)], [3, 3, 0]);
    });
    test('json round trip', () {
      final c = Cut(start: 1, end: 5, length: 6, bounce: true, smooth: true, volume: .4).pace(2, 3, .5);
      expect(jsonEncode(Cut.from(jsonDecode(jsonEncode(c.toJson())) as Map).toJson()), jsonEncode(c.toJson()));
    });
  });

  group('board', () {
    final m = [for (var i = 0; i < 4; i++) Media('a$i.jpg', aspect: 1.5)];
    test('slideshow timing', () {
      final b = Board.slideshow([m[0], Media('v.mp4', clip: Cut(end: 3, length: 3)), m[1]]);
      expect(b.seconds, 5);
      expect(b.at(.5), (0, .5));
      expect(b.at(1), (1, 0.0));
      expect(b.at(4.5), (2, .5));
      expect(b.at(99).$1, 2);
      expect(b.startOf(2), 4);
    });
    test('collage picks a layout that holds everything', () {
      final b = Board.collage(m);
      expect(b.scenes.single.layers.length, 4);
      expect({for (final l in b.scenes.single.layers) l.id}.length, 4);
      expect(b.nextId, 5);
      for (final l in b.scenes.single.layers) {
        expect(l.pos.dx - l.w / 2, greaterThanOrEqualTo(-1e-9));
        expect(l.pos.dy + l.h * b.ratio / 2, lessThanOrEqualTo(1 + 1e-9));
      }
    });
    test('json round trip', () {
      final b = Board.slideshow(m).withScene(0, Scene(seconds: 2, layers: [Layer(1, LayerKind.text, text: 'chào', angle: .3, flipX: true, blend: 3, opacity: .5), Layer(2, LayerKind.media, media: m[0])]));
      expect(jsonEncode(Board.from(jsonDecode(jsonEncode(b.toJson())) as Map).toJson()), jsonEncode(b.toJson()));
    });
    test('hit follows rotation', () {
      const l = Layer(1, LayerKind.rect, w: .8, h: .1, angle: 1.5707963);
      expect(l.hit(const Offset(500, 800), const Size(1000, 1000)), isTrue);
      expect(l.hit(const Offset(800, 500), const Size(1000, 1000)), isFalse);
    });
  });

  group('preview', () {
    Board two() => Board(movie: true, scenes: [
          for (var i = 1; i < 3; i++) Scene(seconds: 1, layers: [Layer(i, LayerKind.media, media: Media('test/fixtures/photo$i.jpg'))]),
        ]);
    test('a cut never shows a scene whose pictures are not there yet', () async {
      final h = Playhead(two(), (x) => x, const TestVSync());
      Future<void> until(Scene s) async {
        for (var i = 0; i < 100 && !h.projector.holds(s); i++) {
          await Future.delayed(const Duration(milliseconds: 20));
        }
      }

      final a = h.board.scenes[0], b = h.board.scenes[1];
      await until(a);
      expect(h.shown, a);
      h.seek(1.5);
      expect((h.scene, h.shown), (b, a), reason: 'the old scene stays up');
      await until(b);
      expect(h.shown, b);
      h.dispose();
    });
    test('the next scene is opened ahead of its turn', () async {
      final p = Projector((x) => x, side: 200), cut = two().scenes, a = cut[0], b = cut[1];
      await p.ready(a, .5, next: b);
      for (var i = 0; i < 100 && !p.holds(b); i++) {
        await Future.delayed(const Duration(milliseconds: 20));
      }
      expect((p.holds(a), p.holds(b)), (true, true));
      await p.ready(b, 0);
      expect(p.holds(a), isFalse);
      await p.close();
    });
    test('a picture is opened as large as its box needs', () async {
      const wide = Media('a.jpg', aspect: 16 / 9);
      Layer box(double w, double h, [Media m = wide]) => Layer(1, LayerKind.media, media: m, w: w, h: h);
      final tall = Projector((x) => x, side: 1920, ratio: 9 / 16);
      expect(tall.sideFor(box(1, 16 / 9), wide), closeTo(1920 * 16 / 9, 2), reason: 'a landscape covering a tall frame is as high as it');
      expect(tall.sideFor(box(1, 9 / 16), wide), 1080);
      final cut = wide.copy(edit: const Edit(crop: Rect.fromLTWH(0, 0, .5, .5)));
      expect(tall.sideFor(box(1, 9 / 16, cut), cut), 2160, reason: 'what is cut away does not count');
    });
    test('a layer made larger gets a sharper picture', () async {
      final p = Projector((x) => x, side: 800);
      Scene at(double w) => Scene(layers: [Layer(1, LayerKind.media, media: const Media('test/fixtures/photo1.jpg', aspect: 1.5), w: w, h: w / 1.5)]);
      await p.ready(at(.2), 0);
      final small = p.sizeOf(1)!;
      await p.ready(at(1), 0);
      expect(p.sizeOf(1)!.longestSide, greaterThan(small.longestSide * 3));
      expect(p.holds(at(1)), isTrue);
      await p.close();
    });
    test('brush marks follow a layer that was edited again', () async {
      final p = Projector((x) => x, side: 200);
      Scene with_(List<Stroke> s) => Scene(layers: [Layer(1, LayerKind.media, media: Media('test/fixtures/photo1.jpg', edit: Edit(strokes: s)))]);
      const s = Stroke([Offset(.2, .2), Offset(.8, .8)], .1, true);
      await p.ready(with_(const [s]), 0);
      final first = p.maskOf(1);
      expect(first, isNotNull);
      await p.ready(with_(const [s, s]), 0);
      expect(p.maskOf(1), isNot(same(first)));
      await p.ready(with_(const []), 0);
      expect(p.maskOf(1), isNull);
      await p.close();
    });
  });

  group('sound', () {
    Int16List tone(double s, int v) => Int16List.fromList(List.filled((s * 44100).round() * 2, v));
    test('volume, placement and silence', () {
      final o = Mixer.mix([(Cut(end: 1, length: 1), 1.0, 2.0, .5, tone(1, 10000))], 3);
      expect(o.length, 3 * 44100 * 2);
      expect(o[44100], 0);
      expect(o[(44100 * 1.5).round() * 2], closeTo(5000, 3));
      expect(o[(44100 * 2.5).round() * 2], 0);
    });
    test('two loud layers do not wrap round', () {
      final c = Cut(end: 1, length: 1), o = Mixer.mix([(c, 0.0, 1.0, 1.0, tone(1, 30000)), (c, 0.0, 1.0, 1.0, tone(1, 30000))], 1);
      expect(o[44100], inInclusiveRange(29500, 32767));
    });
    test('speed changes length of sound, reverse plays the end first', () {
      final ramp = Int16List.fromList([for (var i = 0; i < 44100; i++) ...[i ~/ 2, i ~/ 2]]);
      final fast = Cut(end: 1, length: 1).pace(0, 1, 2), a = Mixer.mix([(fast, 0.0, 9.0, 1.0, ramp)], 1);
      expect(a[(44100 * .25).round() * 2], closeTo(11025, 40));
      expect(a[(44100 * .8).round() * 2], 0);
      final r = Mixer.mix([(Cut(end: 1, length: 1, reverse: true), 0.0, 1.0, 1.0, ramp)], 1);
      expect(r[(44100 * .25).round() * 2], closeTo(22050 * .75, 40));
    });
    Board cut(double s) => Board(scenes: [Scene(seconds: s, layers: [Layer(1, LayerKind.media, media: Media('a.mp4', clip: Cut(end: s, length: s)))])], movie: true);
    test('stopping and starting while the sound is being mixed waits for one mix', () async {
      codecs.lag = const Duration(milliseconds: 150);
      final s = Sound(), b = cut(.5);
      for (var i = 0; i < 4; i++) {
        s.play(b, (x) => x, 0);
        await Future.delayed(const Duration(milliseconds: 20));
        s.pause();
      }
      await Future.delayed(const Duration(milliseconds: 900));
      expect(codecs.mixed, 1);
      s.close();
    });
    test('a mix that outlives its cut neither fails nor touches the next one', () async {
      codecs.lag = const Duration(milliseconds: 150);
      final s = Sound(), old = s.mix(cut(1), (x) => x);
      await Future.delayed(const Duration(milliseconds: 40));
      s.spoil();
      final fresh = await s.mix(cut(.5), (x) => x);
      expect(await old, isNull);
      expect(await fresh!.length(), 44 + 22050 * 4);
      final late = s.mix(cut(1), (x) => x);
      await Future.delayed(const Duration(milliseconds: 40));
      s.close();
      expect(await late, isNull);
      expect(await fresh.parent.exists(), isFalse);
    });
    test('sound mixed from files in slices is the same as in one go', () async {
      final a = tone(12, 9000), b = tone(3, 14000);
      File w(String n, Int16List p) => File('${dir.path}/$n')..writeAsBytesSync(p.buffer.asUint8List());
      w('a', a);
      w('b', b);
      final long = Cut(end: 12, length: 12).pace(2, 9, .5), back = Cut(end: 3, length: 3, reverse: true, bounce: true).pace(0, 2, 2);
      Mixer.mixFiles([(long, 0, 99, 1, '${dir.path}/a'), (back, 7.3, 20, .7, '${dir.path}/b')], 21.37, '${dir.path}/o');
      final whole = Mixer.mix([(long, 0, 99, 1, a), (back, 7.3, 20, .7, b)], 21.37), cut = File('${dir.path}/o').readAsBytesSync().buffer.asInt16List();
      expect(cut.length, whole.length);
      var far = 0;
      for (var i = 0; i < cut.length; i++) {
        if ((cut[i] - whole[i]).abs() > far) far = (cut[i] - whole[i]).abs();
      }
      expect(far, lessThanOrEqualTo(1));
      expect(whole.any((x) => x.abs() > 3000), isTrue);
    });
    test('wav header', () async {
      final w = (await Mixer.wavFile(File('${dir.path}/p')..writeAsBytesSync(Uint8List(400)), '${dir.path}/w')).readAsBytesSync(), d = ByteData.sublistView(w);
      expect(ascii.decode(w.sublist(0, 4)), 'RIFF');
      expect(d.getUint32(4, Endian.little), 436);
      expect(d.getUint32(40, Endian.little), 400);
      expect(w.length, 444);
    });
  });

  test('cutter renders every frame at the right source second, then cleans up', () async {
    final out = File('${dir.path}/o.mp4');
    final b = boardOf(Media('v.mp4', aspect: 16 / 9, clip: Cut(end: 2, length: 4, reverse: true)));
    var last = 0.0;
    final r = await Cutter().run(b, (f) => f, out, side: 320, fps: 10, onProgress: (v) => last = v);
    expect(r, isNotNull);
    expect(codecs.pushed, 20);
    expect(codecs.size, (320, 180));
    expect(codecs.pcmGiven, isNotNull);
    expect(last, 1);
    expect(codecs.asked.first, closeTo(2, .01));
    expect(codecs.asked.last, closeTo(.1, .01));
    expect(codecs.closed, codecs.opened);
  });
  test('smooth slow motion never asks the decoder to go back', () async {
    final b = boardOf(Media('v.mp4', aspect: 16 / 9, clip: Cut(end: 1, length: 4, smooth: true).pace(0, 1, .2)));
    await Cutter().run(b, (f) => f, File('${dir.path}/o.mp4'), side: 64, fps: 30);
    expect(codecs.pushed, 150);
    expect(codecs.asked, [...codecs.asked]..sort());
    expect(codecs.asked.length, lessThanOrEqualTo(32));
  });
  test('a phone that cannot write the full size gets a smaller film', () async {
    final square = boardOf(Media('v.mp4', aspect: 1, clip: Cut(end: 1, length: 4)));
    codecs.most = 1300;
    expect(await Cutter().run(square, (f) => f, File('${dir.path}/o.mp4'), side: 1920, fps: 2), isNotNull);
    expect(codecs.size, (1280, 1280));
    codecs.most = 100;
    await expectLater(Cutter().run(square, (f) => f, File('${dir.path}/o.mp4'), side: 1920, fps: 2), throwsA(anything));
    expect(codecs.closed, codecs.opened);
  });
  test('a film whose encoder is taken away is begun once more, not for ever', () async {
    final b = boardOf(Media('v.mp4', aspect: 16 / 9, clip: Cut(end: 2, length: 4)));
    codecs.taken.add(5);
    var last = 0.0;
    expect(await Cutter().run(b, (f) => f, File('${dir.path}/o.mp4'), side: 64, fps: 10, onProgress: (v) => last = v), isNotNull);
    expect(codecs.pushed, 5 + 20);
    expect(last, 1);
    expect(codecs.closed, codecs.opened);
    codecs.taken.addAll([30, 35]);
    await expectLater(Cutter().run(b, (f) => f, File('${dir.path}/o.mp4'), side: 64, fps: 10), throwsA(isA<PlatformException>()));
    expect(codecs.pushed, 35);
    expect(codecs.closed, codecs.opened);
  });
  test('a cancelled cut tells the encoder', () async {
    final c = Cutter();
    final r = await c.run(boardOf(Media('v.mp4', aspect: 1, clip: Cut(end: 2, length: 4))), (f) => f, File('${dir.path}/o.mp4'), side: 64, fps: 10, onProgress: (v) => v > .3 ? c.cancel() : null);
    expect(r, isNull);
    expect(codecs.cancelled, 9);
    expect(codecs.closed, codecs.opened);
  });

  group('edit', () {
    test('json round trip', () {
      const e = Edit(film: 'xoai', fx: Fx.vhs, fxAmount: .7, leak: Leak.side, frame: Frame.instant, stamp: true, turns: 3, values: {Tool.exposure: -.2, Tool.straighten: .5}, captions: [Caption('Đà Lạt', size: .2, align: 3)]);
      expect(jsonEncode(Edit.from(jsonDecode(jsonEncode(e.toJson())) as Map).toJson()), jsonEncode(e.toJson()));
    });
    test('unknown names from a newer version do not break the library', () {
      final j = const Edit(film: 'xoai').toJson();
      expect(() => Edit.from({...j, 'film': 'khong-co', 'fx': 'tuong-lai', 'zzz': 1}), returnsNormally);
    });
  });

  group('library', () {
    Future<Library> open() async {
      final l = Library(dir);
      await l.load();
      return l;
    }

    test('survives a restart', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg', edit: const Edit(film: 'xoai'), place: (10.77, 106.69));
      final v = File('${dir.path}/in.mp4')..writeAsBytesSync([1]);
      final m = await a.add(v.path);
      a.love(p.id);
      await a.addBoard(Board.collage([p.media]));
      a.prefs.film = 'neon';
      await a.save();
      final b = await open();
      expect(b.photos.length, 3);
      expect(b.byId(p.id)!.loved, isTrue);
      expect(b.byId(p.id)!.place, (10.77, 106.69));
      expect(b.byId(m.id)!.seconds, 4);
      expect(b.photos.first.isBoard, isTrue);
      expect(b.prefs.film, 'neon');
      expect(b.thumb(b.byId(p.id)!).existsSync(), isTrue);
    });
    test('falls back to the last good copy and keeps the broken one', () async {
      final a = await open();
      await a.add('test/fixtures/photo1.jpg');
      await a.save();
      await a.save();
      File('${dir.path}/library.json').writeAsStringSync('{"photos": [');
      final b = await open();
      expect(b.photos.length, 1);
      expect(dir.listSync().where((f) => f.path.endsWith('.broken')).length, 1);
      await b.save();
      final backup = File('${dir.path}/library.json.bak');
      expect(jsonDecode(backup.readAsStringSync())['photos'], hasLength(1));
    });
    test('one senseless entry leaves the others alone, and lost pictures come back', () async {
      final a = Library(dir);
      await a.load();
      final p = await a.add('test/fixtures/photo1.jpg', edit: const Edit(film: 'neon')), q = await a.add('test/fixtures/photo2.jpg');
      await a.save();
      final f = File('${dir.path}/library.json'), j = jsonDecode(f.readAsStringSync()) as Map;
      ((j['photos'] as List).firstWhere((x) => (x as Map)['id'] == q.id) as Map)['taken'] = 'gibberish';
      f.writeAsStringSync(jsonEncode(j));
      final b = Library(dir);
      await b.load();
      expect(b.byId(p.id)!.edit.film, 'neon');
      for (var i = 0; i < 100 && b.byId(q.id) == null; i++) {
        await Future.delayed(const Duration(milliseconds: 30));
      }
      expect(b.byId(q.id), isNotNull);
      await b.save();
      // Both copies gone: every picture is still in the folder.
      f.writeAsStringSync('{');
      File('${f.path}.bak').writeAsStringSync('');
      final c = Library(dir);
      await c.load();
      for (var i = 0; i < 100 && c.photos.length < 2; i++) {
        await Future.delayed(const Duration(milliseconds: 30));
      }
      expect({for (final x in c.photos) x.id}, {p.id, q.id});
      await Future.delayed(const Duration(milliseconds: 100));
      await c.save();
    });
    test('an edit that cannot reach the disk is reported, not swallowed', () async {
      final a = Library(dir);
      await a.load();
      final p = await a.add('test/fixtures/photo1.jpg');
      final wall = Directory('${dir.path}/library.json.tmp')..createSync(); // Nothing can be written under this name now.
      await expectLater(a.commit(p.id, const Edit(film: 'neon')), throwsA(isA<FileSystemException>()));
      await expectLater(a.add('test/fixtures/photo2.jpg'), throwsA(isA<FileSystemException>()));
      expect(a.photos.length, 1);
      wall.deleteSync();
      await a.commit(p.id, const Edit(film: 'neon'));
    });
    test('a shot from our camera is moved in, and stays when the phone is full', () async {
      final a = Library(dir);
      await a.load();
      final wall = Directory('${dir.path}/library.json.tmp')..createSync();
      final shot = File('test/fixtures/photo1.jpg').copySync('${dir.path}/CAP1.jpg');
      final p = await a.add(shot.path, own: true);
      expect(shot.existsSync(), isFalse);
      expect(a.photos.single.id, p.id);
      expect(File(a.pathOf(p.file)).existsSync(), isTrue);
      wall.deleteSync();
      // The app is ended before anything else is written: the next start finds the shot in the folder.
      final b = Library(dir);
      await b.load();
      for (var i = 0; i < 100 && b.photos.isEmpty; i++) {
        await Future.delayed(const Duration(milliseconds: 30));
      }
      expect(b.photos.single.id, p.id);
      expect(b.prefs.welcomed, isFalse);
      await b.save();
    });
    test('pictures the index never heard of come back in their place, half copies do not', () async {
      final a = Library(dir);
      await a.load();
      final p = await a.add('test/fixtures/photo1.jpg');
      final early = p.taken.subtract(const Duration(days: 9)).microsecondsSinceEpoch;
      File('test/fixtures/photo2.jpg').copySync('${dir.path}/photo_${early}_0.jpg');
      File('test/fixtures/photo2.jpg').copySync('${dir.path}/photo_${early}_1.jpg.part');
      final b = Library(dir);
      await b.load();
      for (var i = 0; i < 100 && b.photos.length < 2; i++) {
        await Future.delayed(const Duration(milliseconds: 30));
      }
      await b.save();
      expect([for (final x in b.photos) x.id], [p.id, '${early}_0']);
    });
    test('a copy of a retouched picture can still go back to the original', () async {
      final a = Library(dir);
      await a.load();
      final p = await a.add('test/fixtures/photo1.jpg');
      File('test/fixtures/photo2.jpg').copySync('${dir.path}/heal_${p.id}_1.jpg');
      await a.commit(p.id, Edit(healed: 'heal_${p.id}_1.jpg'));
      final q = await a.duplicate(p.id);
      expect(q.edited, isTrue);
      expect(File(a.pathOf(q.file)).readAsBytesSync(), File('test/fixtures/photo1.jpg').readAsBytesSync());
      await a.remove([p.id]);
      expect(File(a.sourceOf(q)).existsSync(), isTrue);
    });
    test('the board on the table waits for the next visit', () async {
      final a = Library(dir);
      await a.load();
      expect(await a.laidBoard(), isNull);
      final p = await a.add('test/fixtures/photo1.jpg', shot: DateTime(2019, 5, 4));
      await a.layBoard(Board.collage([p.media]), 'x');
      final (b, id) = (await a.laidBoard())!;
      expect(id, 'x');
      expect(b.media.single.at, DateTime(2019, 5, 4), reason: 'the date printed in the corner');
      await a.layBoard(null);
      expect(await a.laidBoard(), isNull);
    });
    test('a draft is whole or not there at all', () async {
      final a = Library(dir);
      await a.load();
      final p = await a.add('test/fixtures/photo1.jpg');
      await a.layBoard(Board.collage([p.media]), 'x');
      Directory('${dir.path}/draft_board.json.tmp').createSync(); // As good as a full phone: the new one cannot be written.
      await a.layBoard(Board.collage([p.media, p.media]), 'y');
      expect((await a.laidBoard())!.$2, 'x', reason: 'the last good one stays');
    });
    test('an entry that cannot be read is kept aside before the next save', () async {
      final a = Library(dir);
      await a.load();
      await a.add('test/fixtures/photo1.jpg');
      await a.save();
      final f = File('${dir.path}/library.json'), j = jsonDecode(f.readAsStringSync()) as Map;
      (j['photos'] as List).add({'id': 'nonsense'});
      f.writeAsStringSync(jsonEncode(j));
      final b = Library(dir);
      await b.load();
      expect(b.photos, hasLength(1));
      final aside = dir.listSync().whereType<File>().where((x) => x.path.endsWith('.broken')).toList();
      expect(aside.single.readAsStringSync(), contains('nonsense'));
    });
    test('a board that could not be saved does not come twice', () async {
      final a = Library(dir);
      await a.load();
      final p = await a.add('test/fixtures/photo1.jpg'), wall = Directory('${dir.path}/library.json.tmp')..createSync();
      await expectLater(a.addBoard(Board.collage([p.media])), throwsA(isA<FileSystemException>()));
      expect(a.photos, hasLength(1));
      wall.deleteSync();
      await a.addBoard(Board.collage([p.media]));
      expect(a.photos, hasLength(2));
    });
    test('a new version is made in one go, and a place may follow the picture', () async {
      final a = Library(dir);
      await a.load();
      final p = await a.add('test/fixtures/photo1.jpg', edit: const Edit(film: 'xoai'));
      final q = await a.duplicate(p.id, edit: const Edit(film: 'than'));
      expect((a.byId(p.id)!.edit.film, q.edit.film), ('xoai', 'than'));
      a.locate(p.id, null);
      expect(a.byId(p.id)!.place, isNull);
      a.locate(p.id, (21.0, 105.8));
      await a.save();
      final b = Library(dir);
      await b.load();
      expect(b.byId(p.id)!.place, (21.0, 105.8));
    });
    test('redraws a missing thumbnail', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg');
      await a.save();
      a.thumb(p).deleteSync();
      final b = await open();
      for (var i = 0; i < 40 && !b.thumb(b.photos.first).existsSync(); i++) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      expect(b.thumb(b.photos.first).existsSync(), isTrue);
      await b.save();
    });
    test('sweeps only retouched copies nobody uses', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg');
      for (final n in ['heal_used.jpg', 'heal_draft.jpg', 'heal_old.jpg', 'photo_stray.jpg']) {
        await File(a.pathOf(p.file)).copy(a.pathOf(n));
      }
      await a.commit(p.id, const Edit(healed: 'heal_used.jpg'));
      File(a.pathOf('draft_x.json')).writeAsStringSync('{"edit":{"heal":"heal_draft.jpg"}}');
      await a.save();
      await open();
      await Future.delayed(const Duration(milliseconds: 400));
      expect([for (final n in ['heal_used.jpg', 'heal_draft.jpg', 'heal_old.jpg', 'photo_stray.jpg']) File(a.pathOf(n)).existsSync()], [true, true, false, true]);
    });
    test('keeps a retouched photo that only the backup index still references', () async {
      final library = await open();
      final photo = await library.add('test/fixtures/photo1.jpg');
      const name = 'heal_previous.jpg';
      await File(library.pathOf(photo.file)).copy(library.pathOf(name));
      await File(library.pathOf('heal_unused.jpg')).create();
      await library.commit(photo.id, const Edit(healed: name));
      await library.commit(photo.id, Edit.empty);

      await open();
      final unused = File(library.pathOf('heal_unused.jpg'));
      for (var i = 0; i < 20 && await unused.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(await unused.exists(), isFalse);

      await File(library.pathOf('library.json')).writeAsString('{');
      final restored = await open();
      final recovered = restored.byId(photo.id)!;
      expect(recovered.edit.healed, name);
      expect(await File(restored.sourceOf(recovered)).exists(), isTrue);
      final exported = await restored.export(recovered, side: 320);
      expect(await exported!.length(), greaterThan(0));
    });
    test('deleting keeps originals a board still uses', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg'), q = await a.add('test/fixtures/photo2.jpg');
      await a.addBoard(Board.collage([p.media]));
      await a.remove([p.id, q.id]);
      expect(File(a.pathOf(p.file)).existsSync(), isTrue);
      expect(File(a.pathOf(q.file)).existsSync(), isFalse);
      expect(a.photos.length, 1);
      await a.save();
    });
    test('a deleted picture does not come back once its board is gone', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg');
      final b = await a.addBoard(Board.collage([p.media]));
      await a.remove([p.id]);
      final c = await open();
      await Future.delayed(const Duration(milliseconds: 300));
      expect(c.photos.single.id, b.id);
      expect(File(a.pathOf(p.file)).existsSync(), isTrue, reason: 'the board shows it');
      await c.remove([b.id]);
      final d = await open();
      await Future.delayed(const Duration(milliseconds: 300));
      expect(d.photos, isEmpty);
      expect(File(a.pathOf(p.file)).existsSync(), isFalse);
      await d.save();
    });
    test('deleting frees room on a full phone', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg');
      Directory('${a.root.path}/library.json.tmp').createSync(); // The index cannot be written.
      await expectLater(a.remove([p.id]), throwsA(isA<FileSystemException>()));
      expect(File(a.pathOf(p.file)).existsSync(), isFalse);
      Directory('${a.root.path}/library.json.tmp').deleteSync();
      await a.save();
    });
    test('deleting keeps what lies on the unfinished board', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg'), q = await a.add('test/fixtures/photo2.jpg');
      await a.layBoard(Board.collage([p.media]));
      await a.remove([p.id, q.id]);
      expect([File(a.pathOf(p.file)).existsSync(), File(a.pathOf(q.file)).existsSync()], [true, false]);
      await a.save();
    });
    test('deleting the original keeps the retouched copy its new version shows', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg');
      final heal = 'heal_${p.id}_7.jpg';
      await File(a.pathOf(p.file)).copy(a.pathOf(heal));
      final copy = await a.duplicate(p.id);
      await a.commit(copy.id, Edit(healed: heal));
      await a.remove([p.id]);
      expect(File(a.pathOf(heal)).existsSync(), isTrue);
      expect(File(a.pathOf(p.file)).existsSync(), isFalse);
      await a.save();
    });
    test('a heart given while a photo is being saved stays, and two saves keep their order', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg');
      final one = a.commit(p.id, const Edit(film: 'xoai')), two = a.commit(p.id, const Edit(film: 'neon'));
      a.love(p.id);
      await Future.wait([one, two]);
      final now = a.byId(p.id)!;
      expect((now.loved, now.edit.film), (true, 'neon'));
      expect(a.thumb(now).existsSync(), isTrue);
      final late = a.commit(p.id, Edit.empty);
      await a.remove([p.id]);
      await late;
      expect(a.photos, isEmpty);
      expect(dir.listSync().where((f) => f.path.contains('thumb_${p.id}')), isEmpty);
      await a.save();
    });
    test('a print that was lent out is never written over', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg', place: (10.5, 106.5));
      final lent = await a.export(p, side: 400, place: false), own = await a.export(p, side: 400, place: true);
      expect(lent!.path, isNot(own!.path));
      expect(await lent.length(), lessThan(await own.length()));
      await a.save();
    });
    test('refuses what it cannot open and leaves no litter', () async {
      final a = await open();
      final bad = File('${dir.path}/x.jpg')..writeAsStringSync('không phải ảnh');
      await expectLater(a.add(bad.path), throwsA(isA<Unsupported>()));
      await expectLater(a.add('a/b.CR3'), throwsA(isA<Unsupported>()));
      expect(dir.listSync().where((f) => f.path.contains('photo_')), isEmpty);
    });
    test('sealed frames stay hidden until developed', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg', sealed: true);
      expect(a.photos, isEmpty);
      expect(a.latent.length, 1);
      a.develop(p.id);
      expect(a.photos.length, 1);
      await a.save();
    });
    test('place goes into a file only when asked', () async {
      final a = await open();
      final p = await a.add('test/fixtures/photo1.jpg', place: (10.77, 106.69));
      // Only the notes in front of the picture count: anywhere in the picture itself these two bytes turn up by chance.
      Future<bool> has(bool place) async {
        final b = (await a.export(p, side: 400, place: place))!.readAsBytesSync();
        var end = 2;
        while (b[end + 1] != 0xDA) {
          end += 2 + (b[end + 2] << 8 | b[end + 3]);
        }
        return latin1.decode(b.sublist(0, end)).contains('\x88\x25');
      }

      expect(await has(true), isTrue);
      expect(await has(false), isFalse);
      await a.save();
    });
  });

  test('which way up the phone is held', () {
    expect(heldAs(0, 9.8), DeviceOrientation.portraitUp);
    expect(heldAs(9.6, 1), DeviceOrientation.landscapeLeft);
    expect(heldAs(-9.6, 1), DeviceOrientation.landscapeRight);
    expect(heldAs(.2, -9.7), DeviceOrientation.portraitDown);
    expect(heldAs(.3, 1), isNull);
    expect(heldAs(7, 7), isNull);
  });

  test('a turned screen keeps up as up, and marks on what they were put on', () {
    // Held the way the screen stands, the pull is always towards its lower edge.
    for (final (held, quarters) in [(const Offset(0, 9.8), 0), (const Offset(9.8, 0), 1), (const Offset(0, -9.8), 2), (const Offset(-9.8, 0), 3)]) {
      final up = onScreen(held, quarters);
      expect(up.dx, closeTo(0, 1e-9));
      expect(up.dy, closeTo(9.8, 1e-9));
    }
    const p = Offset(.25, .1);
    expect(markAfter(null, 1), isNull);
    expect(markAfter(p, 0), p);
    expect(markAfter(p, 1), const Offset(.1, .75));
    expect((markAfter(markAfter(p, 1), 3)! - p).distance, lessThan(1e-9));
  });
  test('a new prompt every Thursday', () {
    expect(Prompt.weekOf(DateTime.utc(2026, 1, 1)), 0);
    expect(Prompt.weekOf(DateTime.utc(2026, 1, 7, 23)), 0);
    expect(Prompt.weekOf(DateTime.utc(2026, 1, 8)), 1);
    expect(Prompt.daysLeft(DateTime.utc(2026, 1, 1)), 7);
    expect(Prompt.daysLeft(DateTime.utc(2026, 1, 7)), 1);
    expect(Prompt.of(prompts.length).title, prompts.first.title);
    expect(prompts.map((p) => hashtag(p.title)), everyElement(matches(RegExp(r'^[\p{L}\p{N}]+$', unicode: true))));
  });
}
