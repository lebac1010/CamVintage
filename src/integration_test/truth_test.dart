import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' hide Layer;
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/data/phone.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart' as app;
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/camera.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/screens/editor_panels.dart' show Timeline;
import 'package:hien/ui/screens/home.dart';
import 'package:hien/ui/screens/shelf.dart';
import 'package:hien/ui/screens/viewer.dart';
import 'package:hien/ui/screens/welcome.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/widgets/parts.dart';
import 'package:integration_test/integration_test.dart';

/// Nothing is believed to work until its effect was seen: every dial, film, effect and border must change the picture,
/// what is shown must be what is exported, and every gesture must do what it promises.
/// Run with TEST=truth `tool/e2e_ios.sh <simulator id> <clip.mp4> [display]`.
const box = String.fromEnvironment('BOX'), only = String.fromEnvironment('ONLY');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  late Library lib;
  final failed = <String>[];
  var ok = 0;

  Future<void> wait(WidgetTester t, [int ms = 500]) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, String what, [int s = 12]) async {
    final end = DateTime.now().add(Duration(seconds: s));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('waited too long for $what');
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  BuildContext hub(WidgetTester t) => t.element(find.byType(app.Hub, skipOffstage: false));
  Future<void> home(WidgetTester t) async {
    Navigator.of(hub(t)).popUntil((r) => r.isFirst);
    await wait(t, 700);
    for (final f in lib.root.listSync().whereType<File>()) {
      if (f.path.contains('/draft_')) f.deleteSync(); // One check does not ask the next about unfinished work.
    }
  }

  Future<void> go(WidgetTester t, Widget w, [int ms = 1600]) async {
    Navigator.push(hub(t), Lift(w)).ignore();
    await wait(t, ms);
  }

  /// One check. A failure is written down with a picture, and the next one starts from the table.
  Future<void> check(WidgetTester t, String what, Future<void> Function() f) async {
    if (only != '' && !RegExp(only).hasMatch(what)) return;
    try {
      await f();
      ok++;
      debugPrint('TRUTH ok $what');
    } catch (e) {
      failed.add(what);
      debugPrint('TRUTH FAIL $what: ${'$e'.replaceAll('\n', ' ')}');
      debugPrint('E2E-SHOT hong_${failed.length}');
      await wait(t, 1200);
    }
    await home(t);
  }

  Future<void> tap(WidgetTester t, Object what) async {
    final f = what is Finder ? what : find.bySemanticsLabel(what as String);
    await until(t, () => f.hitTestable().evaluate().isNotEmpty, '$what');
    await t.tap(f.hitTestable().last);
    await wait(t);
  }

  Future<void> pull(WidgetTester t, Offset from, Offset by, {int hold = 0}) async {
    final g = await t.startGesture(from);
    if (hold > 0) await wait(t, hold);
    for (var i = 0; i < 16; i++) {
      await g.moveBy(by / 16);
      await t.pump(const Duration(milliseconds: 25));
    }
    await g.up();
    await wait(t);
  }

  /// Two fingers around [at], from [a] to [b] away from it.
  Future<void> pinch(WidgetTester t, Offset at, Offset a, Offset b) async {
    final x = await t.startGesture(at + a, pointer: 31), y = await t.startGesture(at - a, pointer: 32);
    final d = (b - a) / 16;
    for (var i = 0; i < 16; i++) {
      await x.moveBy(d);
      await y.moveBy(-d);
      await t.pump(const Duration(milliseconds: 25));
    }
    await x.up();
    await y.up();
    await wait(t);
  }

  Future<Uint8List> raw(ui.Image im) async => (await im.toByteData())!.buffer.asUint8List();
  double apart(Uint8List a, Uint8List b) {
    if (a.length != b.length) return 255;
    var s = 0;
    for (var i = 0; i < a.length; i++) {
      s += (a[i] - b[i]).abs();
    }
    return s / a.length * 4 / 3; // Alpha never differs.
  }

  Future<Uint8List> screen(WidgetTester t, Finder f, [double ratio = .4]) async {
    final view = t.binding.renderViews.first, dpr = t.view.devicePixelRatio, r = t.getRect(f);
    // ignore: invalid_use_of_protected_member
    final im = await (view.layer! as OffsetLayer).toImage(Rect.fromLTRB(r.left * dpr, r.top * dpr, r.right * dpr, r.bottom * dpr), pixelRatio: ratio);
    final b = await raw(im);
    im.dispose();
    return b;
  }

  final stage = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_StagePainter');
  EditorState ed(WidgetTester t) => t.state<EditorState>(find.byType(EditorRoom).last);
  Board bd(WidgetTester t) => (t.state(find.byType(BoardRoom)) as dynamic).b as Board;

  /// Kept beside the log when two pictures that should be one are not.
  Future<void> keep(String name, Uint8List px, int w) async {
    final c = await ui.ImmutableBuffer.fromUint8List(px), d = ui.ImageDescriptor.raw(c, width: w, height: px.length ~/ 4 ~/ w, pixelFormat: ui.PixelFormat.rgba8888);
    final im = (await (await d.instantiateCodec()).getNextFrame()).image, b = await im.toByteData(format: ui.ImageByteFormat.png);
    await File('$box/out_$name.png').writeAsBytes(b!.buffer.asUint8List());
  }

  Future<void> films2(WidgetTester t) async {
    await check(t, 'film files: greys and colours come back as they went in', () async {
      const w = 320, h = 180;
      const five = [Color(0xFF202020), Color(0xFF606060), Color(0xFF808080), Color(0xFFC0C0C0), Color(0xFFB04030)];
      final px = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        final c = five[(i % w) ~/ (w / 5)].toARGB32();
        px.setAll(i * 4, [c >> 16 & 255, c >> 8 & 255, c & 255, 255]);
      }
      final out = '$box/grey.mp4', id = await Codecs.I.encode(out, w, h, 30, at: DateTime(2020, 5, 17, 9, 30), place: (21.0285, 105.8542));
      for (var i = 0; i < 20; i++) {
        await Codecs.I.push(id, px);
      }
      await Codecs.I.finish(id);
      final d = await Codecs.I.open(out, w), im = await Codecs.I.frame(d, .3), got = await raw(im);
      await Codecs.I.close(d);
      final o = [for (var i = 0; i < 5; i++) (h ~/ 2 * im.width + (i + .5) * im.width ~/ 5) * 4];
      debugPrint('TRUTH note greys 32 96 128 192 and 176/64/48 came back as ${[for (final x in o) got.sublist(x, x + 3)]}');
      for (var i = 0; i < 5; i++) {
        final c = five[i].toARGB32();
        for (final (k, v) in [c >> 16 & 255, c >> 8 & 255, c & 255].indexed) {
          expect(got[o[i] + k], closeTo(v, 5), reason: 'field $i');
        }
      }
      expect(await Phone.taken(out), DateTime(2020, 5, 17, 9, 30));
    });
  }

  Future<void> effects(WidgetTester t) async {
    final face = await Lab.I.open('$box/photo2.jpg', longSide: 700), lake = await Lab.I.open('$box/photo1.jpg', longSide: 700);
    Future<Uint8List> look(Plate p, Edit e, [double side = 300]) async {
      final im = await Lab.I.render(p, e, longSide: side, date: DateTime(2024, 2, 29)), b = await raw(im);
      im.dispose();
      return b;
    }

    /// The strongest of the two sample pictures counts: skin tone has nothing to do on a lake.
    Future<double> moves(Edit a, Edit b) async {
      final x = apart(await look(face, a), await look(face, b)), y = apart(await look(lake, a), await look(lake, b));
      return x > y ? x : y;
    }

    Future<void> all(String what, Iterable<(String, Edit, Edit)> pairs, double least) async {
      final weak = <String>[], seen = <String>[];
      for (final (n, a, b) in pairs) {
        final d = await moves(a, b);
        seen.add('$n ${d.toStringAsFixed(1)}');
        if (d < least) weak.add('$n $d');
      }
      debugPrint('TRUTH note $what: ${seen.join(', ')}');
      expect(weak, isEmpty, reason: 'no effect to be seen');
    }

    const none = Edit(), grainy = Edit(film: 'than', values: {Tool.grain: .8});
    await check(t, 'every dial changes the picture, at both ends', () => all('dials', [
          for (final v in Tool.values.where((v) => v != Tool.sharpen)) // It has a check of its own.
            for (final x in {if (v.min < 0) v.min, v.max})
              v == Tool.grainSize ? ('${v.name} $x', grainy, grainy.set(v, x)) : ('${v.name} $x', none, none.set(v, x)),
        ], .3));
    await check(t, 'sharpness is seen at full size, and is the same on the screen and in the print', () async {
      const crisp = Edit(values: {Tool.sharpen: 1});
      final small = await Lab.I.open('$box/photo1.jpg', longSide: 900), large = await Lab.I.open('$box/photo1.jpg', longSide: 1800);
      final here = apart(await look(small, none, 900), await look(small, crisp, 900)), there = apart(await look(large, none, 900), await look(large, crisp, 900));
      debugPrint('TRUTH note sharpness adds $here on the screen, $there in the print');
      small.dispose();
      large.dispose();
      expect(here, greaterThan(.3));
      expect(there / here, inInclusiveRange(.5, 1.6), reason: 'half the size also loses some of it');
    });
    await check(t, 'every film changes the picture, and no two are the same', () async {
      await all('films', [for (final f in films) (f.id, none, Edit(film: f.id))], 1);
      final prints = {for (final f in films) f.id: await look(lake, Edit(film: f.id), 120)}, twins = <String>[];
      for (final a in films) {
        for (final b in films) {
          if (a.id.compareTo(b.id) < 0 && apart(prints[a.id]!, prints[b.id]!) < .5) twins.add('${a.id}=${b.id}');
        }
      }
      expect(twins, isEmpty);
    });
    await check(t, 'every bath, strength, character and warmth counts', () => all('baths', [
          for (final s in Soak.values.skip(1)) (s.name, const Edit(film: 'via-he'), Edit(film: Film.byId('via-he')!.dip(s).id)),
          ('strength', const Edit(film: 'xoai', strength: 0), const Edit(film: 'xoai')),
          for (final x in [-1.0, 1.0]) ('character $x', const Edit(film: 'xoai'), Edit(film: 'xoai', character: x)),
          for (final x in [-1.0, 1.0]) ('warmth $x', const Edit(film: 'xoai'), Edit(film: 'xoai', warmth: x)),
        ], .5));
    await check(t, 'a film at strength 0 leaves the picture alone', () async => expect(await moves(none, const Edit(film: 'xoai', strength: 0)), lessThan(2.5)));
    await check(t, 'every effect, leak, wear and border counts, and its amount too', () => all('effects', [
          for (final f in Fx.values.skip(1)) ...[(f.name, none, Edit(fx: f)), ('${f.name} amount', Edit(fx: f, fxAmount: .2), Edit(fx: f, fxAmount: 1))],
          for (final f in Leak.values.skip(1)) ...[(f.name, none, Edit(leak: f)), ('${f.name} seed', Edit(leak: f, leakSeed: .1), Edit(leak: f, leakSeed: .8))],
          ('dust', none, const Edit(dust: 1)), ('scratch', none, const Edit(scratch: 1)), ('burnt edge', none, const Edit(burnEdge: 1)),
          for (final f in Frame.values.skip(1)) (f.name, none, Edit(frame: f)),
          ('border colour', const Edit(frame: Frame.color), const Edit(frame: Frame.color, frameColor: 0xFF2A6FB5)),
          ('date', none, const Edit(stamp: true)),
          ('words', none, const Edit(captions: [Caption('RetroReel')])),
          for (var i = 1; i < tintColors.length; i++) ('tint $i', const Edit(values: {Tool.shadowTint: 1}), Edit(values: const {Tool.shadowTint: 1}, shadowHue: (none.shadowHue + i) % tintColors.length)),
        ], .15));
    await check(t, 'each colour dial moves its own colour most', () async {
      // Six fields: red, orange, yellow / green, blue, violet.
      const six = [Color(0xFFD03028), Color(0xFFE08A30), Color(0xFFD8C840), Color(0xFF38A050), Color(0xFF3070D0), Color(0xFF8848C0)];
      final rec = ui.PictureRecorder(), c = Canvas(rec);
      for (var i = 0; i < 6; i++) {
        c.drawRect(Rect.fromLTWH(i % 3 * 100, i ~/ 3 * 100, 100, 100), Paint()..color = six[i]);
      }
      final plate = await Lab.I.fromImage(await rec.endRecording().toImage(300, 200));
      final base = await look(plate, none), wrong = <String>[];
      for (var k = 0; k < 18; k++) {
        final now = await look(plate, none.setHsl(k, k % 3 == 1 ? -1 : 1));
        final d = [
          for (var i = 0; i < 6; i++)
            [for (var q = 0; q < 3; q++) (now[((i ~/ 3 * 100 + 50) * 300 + i % 3 * 100 + 50) * 4 + q] - base[((i ~/ 3 * 100 + 50) * 300 + i % 3 * 100 + 50) * 4 + q]).abs()].reduce((a, b) => a + b)
        ];
        final top = d.reduce((a, b) => a > b ? a : b);
        if (d[k ~/ 3] < 12 || d[k ~/ 3] < top) wrong.add('${hslNames[k ~/ 3]} ${k % 3}: $d');
      }
      plate.dispose();
      expect(wrong, isEmpty);
    });
    await check(t, 'brush marks lie under the finger however the picture is turned, mirrored and cut', () async {
      const src = Size(600, 400);
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(Offset.zero & src, Paint()..color = const Color(0xFF707070));
      final plate = await Lab.I.fromImage(await rec.endRecording().toImage(600, 400)), wrong = <String>[];
      for (var turns = 0; turns < 4; turns++) {
        for (final flip in [false, true]) {
          for (final burn in [false, true]) {
            final e = Edit(turns: turns, flip: flip, crop: const Rect.fromLTWH(.1, .2, .7, .7), values: const {Tool.straighten: .3, Tool.skewX: .2});
            const at = Offset(.3, .7);
            final marked = e.copy(strokes: [Stroke([e.toSource(at, src), e.toSource(at + const Offset(.02, 0), src)], .06, burn)]);
            final im = await Lab.I.render(plate, marked, longSide: 300), clean = await Lab.I.render(plate, e, longSide: 300);
            final a = await raw(im), b = await raw(clean);
            int d(Offset p) {
              final o = ((p.dy * im.height).floor() * im.width + (p.dx * im.width).floor()) * 4;
              return a[o + 1] - b[o + 1];
            }

            final here = d(at), far = d(const Offset(.75, .25));
            if ((burn ? -here : here) < 8 || far.abs() > 3) wrong.add('turn $turns flip $flip burn $burn: here $here, far $far');
            im.dispose();
            clean.dispose();
          }
        }
      }
      plate.dispose();
      expect(wrong, isEmpty);
    });
    await check(t, 'turning and mirroring go the way they say', () async {
      final rec = ui.PictureRecorder(), c = Canvas(rec);
      for (final (i, x) in const [Color(0xFFFF0000), Color(0xFF00FF00), Color(0xFF0000FF), Color(0xFFFFFFFF)].indexed) {
        c.drawRect(Rect.fromLTWH(i % 2 * 100, i ~/ 2 * 100, 100, 100), Paint()..color = x);
      }
      final plate = await Lab.I.fromImage(await rec.endRecording().toImage(200, 200));
      Future<String> order(Edit e) async {
        final b = await look(plate, e, 200);
        String at(int x, int y) {
          final o = (y * 200 + x) * 4, r = b[o] > 128, g = b[o + 1] > 128;
          return r && g ? 'w' : (r ? 'r' : (g ? 'g' : 'b'));
        }

        return '${at(50, 50)}${at(150, 50)}${at(50, 150)}${at(150, 150)}';
      }

      expect(await order(none), 'rgbw');
      expect(await order(none.turned()), 'brwg', reason: 'a quarter clockwise');
      expect(await order(none.turned().turned()), 'wbgr');
      expect(await order(none.mirrored()), 'grwb');
      expect(await order(none.turned().mirrored()), 'rbgw', reason: 'mirrors what is seen');
      expect(await order(none.mirrored().mirrored()), 'rgbw');
      plate.dispose();
    });
    face.dispose();
    lake.dispose();
  }

  Future<void> editor(WidgetTester t) async {
    final photo = await lib.add('$box/photo1.jpg', edit: const Edit(film: 'xoai'));
    Future<void> enter() async {
      await go(t, EditorRoom(photo.id), 2200);
      await until(t, () => ed(t).m.plate != null, 'the picture');
    }

    double zoom() => ed(t).view.value.getMaxScaleOnAxis();
    await check(t, 'editor: two fingers zoom on every bench that allows it, one paints', () async {
      await enter();
      final c = t.getCenter(stage);
      await pinch(t, c, const Offset(20, 0), const Offset(70, 0));
      expect(zoom(), greaterThan(1.3));
      ed(t).view.value = Matrix4.identity();
      await tap(t, 'Cọ');
      await pinch(t, c, const Offset(20, 0), const Offset(70, 0));
      expect(zoom(), greaterThan(1.3));
      expect(ed(t).m.edit.strokes, isEmpty, reason: 'two fingers do not paint');
      await pull(t, c, const Offset(40, 10));
      expect(ed(t).m.edit.strokes, hasLength(1));
      await tap(t, find.text('Tô tối'));
      await tap(t, 'Cọ lớn');
      await pull(t, c - const Offset(0, 30), const Offset(40, 0));
      expect(ed(t).m.edit.strokes.last.burn, isTrue);
      expect(ed(t).m.edit.strokes.last.radius, .11);
      await tap(t, 'Hoàn tác');
      expect(ed(t).m.edit.strokes, hasLength(1));
      await tap(t, find.text('Lau hết nét cọ'));
      expect(ed(t).m.edit.strokes, isEmpty);
    });
    await check(t, 'editor: holding the picture shows the original, letting go the print', () async {
      await enter();
      await wait(t, 900);
      final now = await screen(t, stage), g = await t.startGesture(t.getCenter(stage));
      await wait(t, 1100);
      final held = await screen(t, stage);
      await g.up();
      await wait(t);
      expect(apart(now, held), greaterThan(2));
      final back = await screen(t, stage);
      for (final (n, x) in [('now', now), ('held', held), ('back', back)]) {
        await keep('hold_$n', x, (t.getSize(stage).width * t.view.devicePixelRatio * .4).ceil());
      }
      expect(apart(now, back), lessThan(.5));
    });
    await check(t, 'editor: the roll is swiped, and pulled for strength', () async {
      await enter();
      final rack = t.getCenter(find.byType(FilmRack)), was = ed(t).m.edit;
      await pull(t, rack, const Offset(0, 60));
      expect(ed(t).m.edit.strength, lessThan(was.strength - .1));
      await pull(t, rack, const Offset(-240, 0));
      await wait(t, 700);
      expect(ed(t).m.edit.film, isNot(was.film));
      await tap(t, 'Độ ấm');
      await pull(t, t.getCenter(find.byType(Ring)), const Offset(-120, 0));
      expect(ed(t).m.edit.warmth, greaterThan(.1));
      await tap(t, 'Cá tính');
      await pull(t, t.getCenter(find.byType(Ring)), const Offset(120, 0));
      expect(ed(t).m.edit.character, lessThan(-.1));
    });
    await check(t, 'editor: turn, mirror, straighten and free crop', () async {
      await enter();
      await tap(t, 'Cắt');
      await tap(t, 'Xoay 90 độ');
      expect(ed(t).m.edit.turns, 1);
      await tap(t, 'Lật gương');
      expect(ed(t).m.edit.flip, isTrue);
      await pull(t, t.getCenter(find.byType(Ring)), const Offset(-100, 0));
      expect(ed(t).m.edit.v(Tool.straighten), greaterThan(.05));
      final r = t.getRect(find.byType(CropFrame));
      await pull(t, r.centerLeft + const Offset(5, 0), const Offset(60, 0));
      expect(ed(t).m.edit.crop.left, greaterThan(.05));
      expect(ed(t).m.edit.crop.top, 0, reason: 'only the side that was held moves');
      final box = ed(t).m.edit.crop;
      await pull(t, r.center + const Offset(20, 0), const Offset(-40, 0));
      expect(ed(t).m.edit.crop.size.width, closeTo(box.width, 1e-6), reason: 'moving the box keeps its size');
      expect(ed(t).m.edit.crop.left, lessThan(box.left));
    });
    await check(t, 'editor: words are scaled and turned with two fingers', () async {
      await enter();
      ed(t).m.commit('Thêm chữ', ed(t).m.edit.copy(captions: const [Caption('RetroReel')]));
      await tap(t, 'Chữ');
      await t.tapAt(t.getCenter(stage));
      await wait(t);
      final was = ed(t).m.edit.captions.single;
      await pinch(t, t.getCenter(stage), const Offset(15, 0), const Offset(40, 30));
      final now = ed(t).m.edit.captions.single;
      expect(now.size, greaterThan(was.size * 1.2));
      expect(now.angle, isNot(0));
      await tap(t, 'In hoa toàn bộ');
      expect(ed(t).m.edit.captions.single.caps, isTrue);
      await tap(t, 'Xóa chữ');
      expect(ed(t).m.edit.captions, isEmpty);
    });
    await check(t, 'editor: undo and redo walk back exactly', () async {
      await enter();
      final a = ed(t).m, said = <String>['${a.edit.toJson()}'];
      for (final e in [a.edit.set(Tool.contrast, .4), a.edit.turned(), a.edit.copy(fx: Fx.vhs), a.edit.copy(frame: Frame.white)]) {
        a.commit('x', e);
        said.add('${a.edit.toJson()}');
      }
      await wait(t);
      for (var i = 3; i >= 0; i--) {
        await tap(t, 'Hoàn tác');
        expect('${a.edit.toJson()}', said[i]);
      }
      for (var i = 1; i < 5; i++) {
        await tap(t, 'Làm lại');
        expect('${a.edit.toJson()}', said[i]);
      }
    });
    await check(t, 'what the editor shows is what is exported', () async {
      final looks = {
        'film': const Edit(film: 'xoai', values: {Tool.contrast: .3}),
        'cut and turned': Edit(film: 'lua', crop: const Rect.fromLTWH(.1, .1, .6, .7), turns: 1, flip: true),
        'brush': const Edit(strokes: [Stroke([Offset(.4, .4), Offset(.6, .6)], .11, true)]),
        'border and words': const Edit(film: 'phuong', frame: Frame.instant, captions: [Caption('RetroReel', size: .15)]),
        'leak': const Edit(leak: Leak.corner, burnEdge: .5),
      }, wrong = <String>[];
      for (final MapEntry(key: n, value: e) in looks.entries) {
        await lib.commit(photo.id, e);
        await enter();
        final r = t.getRect(stage), shown = await screen(t, stage, 1);
        final f = (await lib.export(lib.byId(photo.id)!, side: 2048, quality: 100))!;
        final im = await Lab.I.picture(await f.readAsBytes(), longSide: 2048);
        final w = (r.width * t.view.devicePixelRatio).ceil(), h = shown.length ~/ 4 ~/ w;
        final rec = ui.PictureRecorder();
        Canvas(rec).drawImageRect(im, Rect.fromLTWH(0, 0, im.width + .0, im.height + .0), Rect.fromLTWH(0, 0, r.width * t.view.devicePixelRatio, r.height * t.view.devicePixelRatio), Paint()..filterQuality = FilterQuality.medium);
        final out = await rec.endRecording().toImage(w, h), d = apart(shown, await raw(out));
        debugPrint('TRUTH note shown and exported, $n: ${d.toStringAsFixed(2)}');
        await keep('${n.split(' ').first}_shown', shown, w);
        await keep('${n.split(' ').first}_printed', await raw(out), w);
        if (d > 6) wrong.add('$n $d');
        await home(t);
      }
      expect(wrong, isEmpty);
    });
  }

  Future<void> film(WidgetTester t) async {
    final clip = await lib.add('$box/clip.mp4');
    Future<void> enter(String group) async {
      await go(t, EditorRoom(clip.id), 2600);
      await tap(t, 'Thời gian');
      await tap(t, find.text(group));
    }

    await check(t, 'film: both handles trim, the head moves, undo brings it back', () async {
      await enter('Cắt đoạn');
      final r = t.getRect(find.byType(Timeline));
      await pull(t, r.centerLeft + const Offset(6, 0), Offset(r.width / 4, 0));
      expect(ed(t).m.clip!.start, closeTo(1, .15));
      await pull(t, r.centerRight - const Offset(6, 0), Offset(-r.width / 4, 0));
      expect(ed(t).m.clip!.end, closeTo(3, .15));
      expect(ed(t).m.clip!.duration, closeTo(2, .3));
      await tap(t, 'Hoàn tác');
      expect(ed(t).m.clip!.end, closeTo(4, .15));
    });
    await check(t, 'film: playing runs, a tap stops it', () async {
      await enter('Cắt đoạn');
      await t.tapAt(t.getCenter(stage));
      await wait(t, 900);
      expect(ed(t).m.playing, isTrue);
      final a = ed(t).m.t;
      await wait(t, 700);
      expect(ed(t).m.t, isNot(a));
      await t.tapAt(t.getCenter(stage));
      await wait(t);
      expect(ed(t).m.playing, isFalse);
    });
    await check(t, 'film: there and back, and the volume', () async {
      await enter('Tiếng và chiều chạy');
      await tap(t, 'Tới rồi lùi');
      expect(ed(t).m.clip!.bounce, isTrue);
      expect(ed(t).m.clip!.duration, closeTo(8, .3));
      await pull(t, t.getCenter(find.byType(Ring)), const Offset(300, 0));
      expect(ed(t).m.clip!.volume, lessThan(.7));
      await tap(t, find.text('Xong'));
      await until(t, () => lib.byId(clip.id)!.clip!.bounce, 'the film to be saved');
      expect(lib.byId(clip.id)!.seconds, closeTo(8, .3));
    });
  }

  Future<void> table(WidgetTester t) async {
    for (final f in ['photo2.jpg', 'photo3.jpg']) {
      await lib.add('$box/$f', edit: Edit(film: f == 'photo2.jpg' ? 'lua' : null));
    }
    await wait(t, 800);
    final all = [for (final p in lib.photos) if (p.kind == Kind.photo) p.id];
    final a = all[0], b = all[1];
    await check(t, 'viewer: swipe turns the page, double tap and pinch zoom, zoomed it does not turn', () async {
      await go(t, Viewer(ids: [a, b], start: a));
      double zoom() => t.widgetList<InteractiveViewer>(find.byType(InteractiveViewer)).first.transformationController!.value.getMaxScaleOnAxis();
      String now() => t.widgetList<Still>(find.byType(Still).hitTestable()).map((s) => s.p.id).join(' '); // None while it slides.
      final c = t.getCenter(find.byType(PageView));
      await pull(t, c, const Offset(-620, 0));
      debugPrint('TRUTH note pages ${[for (final e in find.byType(Still).evaluate()) '${(e.widget as Still).p.id} ${t.getRect(find.byWidget(e.widget))}']}, at $c, wanted $b after $a');
      await until(t, () => now() == b, 'the next page');
      await pull(t, c, const Offset(620, 0));
      await until(t, () => now() == a, 'the page before');
      await t.tapAt(c);
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(c);
      await wait(t);
      expect(zoom(), greaterThan(2));
      await pull(t, c, const Offset(-420, 0));
      await wait(t);
      expect(now(), a, reason: 'a zoomed picture is moved, not turned');
      await t.tapAt(c);
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(c);
      await wait(t);
      expect(zoom(), closeTo(1, .02));
      await pinch(t, c, const Offset(25, 0), const Offset(90, 0));
      expect(zoom(), greaterThan(1.5));
    });
    await check(t, 'viewer: holding shows the original', () async {
      await go(t, Viewer(ids: [b], start: b));
      final f = find.byType(Still), now = await screen(t, f), g = await t.startGesture(t.getCenter(f));
      await wait(t, 1500);
      final held = await screen(t, f);
      await g.up();
      await wait(t);
      expect(apart(now, held), greaterThan(1));
      expect(apart(now, await screen(t, f)), lessThan(.5));
    });
    Future<void> pick(String id) async {
      final f = find.byKey(ValueKey(id));
      await Scrollable.ensureVisible(t.element(find.byKey(ValueKey(id), skipOffstage: false)), alignment: .3);
      await wait(t);
      t.state<HomeState>(find.byType(Home)).picking ? await t.tap(f) : await t.longPress(f);
      await wait(t);
    }

    await check(t, 'table: colours copied from one picture land on the others only', () async {
      final others = {for (final p in lib.photos) if (p.id != a) p.id: '${p.edit.toJson()}'};
      await pick(b);
      await tap(t, 'Chép màu');
      await pick(a);
      await tap(t, 'Dán màu');
      if (find.text('Ghi đè chỉnh sửa?').evaluate().isNotEmpty) await tap(t, find.byType(FilledButton));
      await until(t, () => lib.byId(a)!.edit.film == lib.byId(b)!.edit.film, 'the colours');
      for (final MapEntry(key: id, value: e) in others.entries) {
        expect('${lib.byId(id)!.edit.toJson()}', e);
      }
    });
    await check(t, 'table: copies are made, and several are deleted after asking', () async {
      final n = lib.photos.length;
      await pick(a);
      await pick(b);
      await tap(t, 'Nhân bản');
      await until(t, () => lib.photos.length == n + 2, 'two copies', 20);
      final fresh = [for (final p in lib.photos.take(2)) p];
      for (final p in fresh) {
        expect(File(lib.pathOf(p.file)).existsSync(), isTrue);
      }
      final h = t.state<HomeState>(find.byType(Home));
      if (h.picking) h.clearPicks();
      await wait(t);
      await pick(fresh[0].id);
      await pick(fresh[1].id);
      await tap(t, 'Xóa');
      await tap(t, find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
      await until(t, () => lib.photos.length == n, 'them to go', 20);
      expect(lib.byId(a), isNotNull);
      final im = await lib.still(lib.byId(a)!, side: 200); // The copy's going must not take the original along.
      im.dispose();
    });
    await check(t, 'table: pulling it down raises the camera', () async {
      await Scrollable.ensureVisible(t.element(find.text('Retro\nReel', skipOffstage: false).first));
      Scrollable.of(t.element(find.byType(FilmStrip, skipOffstage: false).first)).position.jumpTo(0);
      await wait(t);
      await pull(t, const Offset(300, 120), const Offset(0, 420));
      await wait(t, 1200);
      await until(t, () => find.byType(CameraRoom).evaluate().isNotEmpty, 'the camera');
    });
  }

  Future<void> boards(WidgetTester t) async {
    final m = [for (final p in lib.photos.where((p) => p.kind == Kind.photo).take(3)) p.media];
    final paper = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == 'BoardPainter');
    Offset spot(Layer l) {
      final r = t.getRect(paper.last);
      return Offset(r.left + l.pos.dx * r.width, r.top + l.pos.dy * r.height);
    }

    await check(t, 'collage: pinch grows and turns a layer; order, mirror, copy, delete and undo', () async {
      await go(t, BoardRoom(board: Board.collage(m)), 2400);
      List<Layer> layers() => bd(t).scenes.first.layers;
      final first = layers().first;
      await t.tapAt(spot(first));
      await wait(t);
      await pinch(t, spot(first), const Offset(20, 0), const Offset(70, 40));
      final big = layers().firstWhere((l) => l.id == first.id);
      expect(big.w, greaterThan(first.w * 1.3));
      expect(big.angle, isNot(0));
      await tap(t, 'Đưa lên');
      expect(layers()[1].id, first.id);
      await tap(t, 'Gương ngang');
      expect(layers()[1].flipX, isTrue);
      final before = await screen(t, paper.last);
      await pull(t, t.getCenter(find.byType(Ring)), const Offset(200, 0));
      expect(layers()[1].opacity, lessThan(.8));
      expect(apart(before, await screen(t, paper.last)), greaterThan(.3));
      await tap(t, 'Nhân bản lớp');
      expect(layers(), hasLength(4));
      await tap(t, 'Xóa lớp');
      expect(layers(), hasLength(3));
      for (var i = 0; i < 6; i++) {
        await tap(t, 'Hoàn tác');
      }
      expect(layers().first.w, first.w);
    });
    await check(t, 'collage: a double tap develops that layer alone', () async {
      await go(t, BoardRoom(board: Board.collage(m)), 2400);
      final l = bd(t).scenes.first.layers.last;
      await t.tapAt(spot(l));
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(spot(l));
      await until(t, () => find.byType(EditorRoom).evaluate().isNotEmpty, 'the darkroom');
      await wait(t, 1800);
      ed(t).m.commit('Phim', ed(t).m.edit.copy(film: 'than'));
      await wait(t);
      await tap(t, find.text('Xong'));
      await wait(t, 900);
      expect([for (final x in bd(t).scenes.first.layers) x.media!.edit.film == 'than'], [for (final x in bd(t).scenes.first.layers) x.id == l.id]);
      expect(lib.photos.any((p) => p.edit.film == 'than' && p.kind == Kind.photo), isFalse, reason: 'the picture on the table keeps its colours');
    });
    await check(t, 'montage: a held scene is dragged to another place, templates and ratio count', () async {
      await go(t, BoardRoom(board: Board.slideshow(m)), 2400);
      final files = [for (final s in bd(t).scenes) s.layers.first.media!.file];
      final from = t.getCenter(find.bySemanticsLabel(RegExp('^Cảnh 1, ')).first), to = t.getCenter(find.bySemanticsLabel(RegExp('^Cảnh 3, ')).first);
      await pull(t, from, to - from + const Offset(30, 0), hold: 700);
      await wait(t, 900);
      expect([for (final s in bd(t).scenes) s.layers.first.media!.file], [files[1], files[2], files[0]]);
      await tap(t, 'Khung, mẫu và nền');
      await tap(t, find.text('1:1'));
      expect(bd(t).ratio, 1);
      await tap(t, 'Màu 3');
      expect(bd(t).scenes.any((s) => s.color == 0xFFFF3A20), isTrue);
    });
  }

  Future<void> memory(WidgetTester t) async {
    await check(t, 'films and recipes are dragged into another order, and it is kept', () async {
      lib.firstPages();
      await go(t, const Organise());
      final id = lib.prefs.filmOrder;
      expect(id, isEmpty);
      final f = find.byIcon(Icons.drag_handle_rounded).hitTestable().first, h = t.getCenter(f);
      await pull(t, h, const Offset(0, -0.0) + const Offset(0, 70));
      await wait(t, 700);
      expect(lib.prefs.filmOrder, isNotEmpty);
      expect(lib.prefs.filmOrder.first, isNot(films.first.id));
      await home(t);
      await go(t, const RecipeBook());
      final was = [for (final r in lib.recipes) r.name], at = t.getCenter(find.byType(RecipeRow).first);
      await pull(t, at, const Offset(0, 90), hold: 700);
      await wait(t, 700);
      expect([for (final r in lib.recipes) r.name], isNot(was));
    });
    await check(t, 'everything is still there after the app was closed', () async {
      lib.prefs
        ..calm = true
        ..geotag = true
        ..quality = 80
        ..light = 2;
      lib.touch();
      await lib.save();
      final again = Library(lib.root);
      await again.load();
      expect('${again.prefs.toJson()}', '${lib.prefs.toJson()}');
      expect([for (final p in again.photos) '${p.toJson()}'], [for (final p in lib.photos) '${p.toJson()}']);
      expect([for (final r in again.recipes) '${r.toJson()}'], [for (final r in lib.recipes) '${r.toJson()}']);
      lib.prefs
        ..calm = false
        ..geotag = false
        ..quality = 95
        ..light = 0;
      lib.touch();
    });
  }

  testWidgets('the truth', (t) async {
    t.platformDispatcher.semanticsEnabledTestValue = false;
    app.main();
    await until(t, () => find.byType(app.Hub).evaluate().isNotEmpty || find.byType(Welcome).evaluate().isNotEmpty, 'the app', 150);
    lib = hub(t).library;
    lib.prefs
      ..tongue = 'vi'
      ..welcomed = true;
    lib.firstPages();
    (hub(t) as Element).markNeedsBuild();
    await wait(t, 1200);
    await films2(t);
    await effects(t);
    await editor(t);
    await film(t);
    await table(t);
    await boards(t);
    await memory(t);
    debugPrint('TRUTH-RESULT $ok ok, ${failed.length} failed');
    debugPrint('E2E-DONE');
    expect(failed, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 14)));
}
