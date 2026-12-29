import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/prompts.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/screens/publish.dart';
import 'package:hien/ui/screens/camera.dart';
import 'package:hien/ui/screens/export.dart';
import 'package:hien/ui/screens/home.dart';
import 'package:hien/ui/screens/shelf.dart';
import 'package:hien/ui/screens/viewer.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/widgets/parts.dart';

import 'harness.dart';

const brand = 'retroreel';

void main() {
  setUpAll(prepare);

  testWidgets('welcome and empty table', (t) async {
    await open(t, photos: 0, welcomed: false);
    await snap(t, 'welcome1');
    await t.tap(find.text(tr('Tiếp')));
    await settle(t, 8);
    await snap(t, 'welcome2');
    await t.tap(find.text(tr('Tiếp')));
    await settle(t, 8);
    await t.tap(find.text(tr('Bật đèn đỏ')));
    await settle(t, 8);
    await snap(t, 'home_empty');
    expect(lib.recipes, hasLength(3));
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('home, select, shelf, wall', (t) async {
    await open(t);
    await settle(t, 10);
    final name = t.renderObject<RenderParagraph>(find.descendant(of: find.text('Retro\nReel').first, matching: find.byType(RichText)).first);
    expect(name.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 10)).map((b) => b.top).toSet().length, 2, reason: 'neither word of the name breaks');
    await snap(t, 'home');
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await settle(t);
    await t.longPress(find.byKey(ValueKey(lib.photos[1].id)));
    await settle(t);
    await snap(t, 'select');
    await t.tap(find.text(tr('Bỏ khoanh')));
    await settle(t);
    await tap(t, 'Kệ phim');
    await snap(t, 'shelf');
    await tap(t, 'Đăng');
    await snap(t, 'outside');
    await tap(t, 'Tôi');
    await snap(t, 'settings');
    await t.tap(find.text(tr('Ban ngày')));
    await settle(t);
    await snap(t, 'settings_day');
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('pulling the table down raises the camera once', (t) async {
    await open(t);
    final g = await t.startGesture(const Offset(200, 300));
    for (var i = 0; i < 20; i++) {
      await g.moveBy(const Offset(0, 30));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(CameraRoom, skipOffstage: false), findsOneWidget);
    await settle(t);
    await snap(t, 'camera_none');
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.byType(CameraRoom, skipOffstage: false), findsNothing);
    await leave(t);
  });

  testWidgets('back goes home first, and a filter lets go of what it hides', (t) async {
    await open(t);
    await tap(t, 'Tôi');
    expect(await t.binding.handlePopRoute(), isTrue);
    await settle(t);
    final home = t.state<HomeState>(find.byType(Home));
    expect(TickerMode.valuesOf(home.context).enabled, isTrue);
    final first = find.byWidgetPredicate((w) => w is Press && (w.label ?? '').startsWith('Ảnh')).first;
    await Scrollable.ensureVisible(t.element(first), alignment: .4);
    await settle(t);
    await t.longPress(first);
    await settle(t);
    expect(home.picking, isTrue);
    await tap(t, 'Lọc ảnh');
    await t.tap(find.text(tr('Chỉ tấm yêu thích')));
    await settle(t);
    expect(home.picking, isFalse);
    await leave(t);
  });

  testWidgets('photos and films keep their own size when they leave together', (t) async {
    await open(t, photos: 2);
    await t.runAsync(() async {
      final f = await File('${dir.path}/clip.mp4').writeAsBytes([0]);
      await lib.add(f.path);
    });
    exportSheet(t.element(find.byType(Home)), lib.photos).ignore();
    await settle(t);
    expect(find.text('4096 px'), findsOneWidget);
    expect(find.text('1080p'), findsOneWidget);
    await snap(t, 'export_mixed');
    await leave(t);
  });

  testWidgets('viewer, export, editor benches', (t) async {
    await open(t);
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await settle(t);
    await t.tap(find.byKey(ValueKey(lib.photos[1].id)));
    await settle(t, 10);
    await snap(t, 'viewer');
    await tap(t, 'Xuất hoặc chia sẻ');
    await snap(t, 'export');
    await t.tapAt(const Offset(200, 80));
    await settle(t);
    await t.tap(find.text(tr('Tráng màu')));
    await settle(t, 14);
    await snap(t, 'edit_film');
    for (final (label, name) in [('Chỉnh', 'light'), ('Cắt', 'crop'), ('Cọ', 'brush'), ('Hiệu ứng', 'fx'), ('Chữ', 'words'), ('Viền', 'frame')]) {
      if (find.bySemanticsLabel(tr(label)).hitTestable().evaluate().isEmpty) {
        await t.drag(find.bySemanticsLabel(tr('Cọ')).first, Offset(Words.rtl ? 260 : -260, 0));
        await settle(t);
      }
      await tap(t, label);
      await snap(t, 'edit_$name');
    }
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('a finger paints with the brush', (t) async {
    await open(t);
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await settle(t);
    await t.tap(find.byKey(ValueKey(lib.photos[1].id)));
    await settle(t, 10);
    await t.tap(find.text(tr('Tráng màu')));
    await settle(t, 14);
    await tap(t, 'Cọ');
    final r = t.state<EditorState>(find.byType(EditorRoom)), at = t.getCenter(find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_StagePainter'));
    for (var i = 1; i <= 2; i++) {
      final g = await t.startGesture(at);
      for (var k = 0; k < 6; k++) {
        await g.moveBy(const Offset(8, 0));
      }
      await g.up();
      await settle(t);
      expect(r.m.edit.strokes, hasLength(i));
    }
    final a = await t.startGesture(at, pointer: 21), b = await t.startGesture(at + const Offset(30, 0), pointer: 22);
    await a.moveBy(const Offset(9, 0));
    await b.moveBy(const Offset(9, 0));
    await a.up();
    await b.up();
    await settle(t);
    expect(r.m.edit.strokes, hasLength(2), reason: 'two fingers zoom, they do not paint');
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('a slow finger moves everything a quick one does', (t) async {
    await open(t);
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await settle(t);
    await t.tap(find.byKey(ValueKey(lib.photos[1].id)));
    await settle(t, 10);
    await t.tap(find.text(tr('Tráng màu')));
    await settle(t, 14);
    final r = t.state<EditorState>(find.byType(EditorRoom)), m = r.m;
    // One point at a time, after a moment's rest: that is how a careful finger moves.
    Future<void> creep(Offset from, Offset step, int n, {int rest = 0}) async {
      final g = await t.startGesture(from);
      if (rest > 0) await t.pump(Duration(milliseconds: rest));
      for (var i = 0; i < n; i++) {
        await g.moveBy(step);
        await t.pump(const Duration(milliseconds: 8));
      }
      await g.up();
      await settle(t);
    }

    await creep(t.getCenter(find.byType(Ring)), const Offset(1, 0), 90);
    expect(m.edit.strength, inExclusiveRange(.6, .95), reason: 'off the notch it started on');
    await tap(t, 'Chỉnh');
    await creep(t.getCenter(find.byType(Ring)), const Offset(-1, 0), 90);
    expect(m.edit.v(Tool.exposure), greaterThan(.2));
    await creep(t.getCenter(find.byType(Ring)), const Offset(1, 0), 160);
    expect(m.edit.v(Tool.exposure), lessThan(-.1), reason: 'and through it');

    await tap(t, 'Cắt');
    Rect box() {
      final r = t.getRect(find.byType(CropFrame)), c = m.edit.crop;
      return Rect.fromLTRB(r.left + c.left * r.width, r.top + c.top * r.height, r.left + c.right * r.width, r.top + c.bottom * r.height);
    }

    await creep(box().centerRight - const Offset(4, 0), Offset(-box().width / 400, 0), 60);
    expect((m.edit.crop.right < .9, m.edit.crop.left, m.edit.crop.height), (true, 0.0, 1.0), reason: 'an edge pulled straight in');
    await creep(box().topCenter + const Offset(0, 4), Offset(0, box().height / 300), 50, rest: 700);
    expect((m.edit.crop.top > .05, m.edit.crop.bottom), (true, 1.0), reason: 'after resting on it');
    final was = m.edit.crop;
    await creep(box().center, const Offset(-1.5, -1.5), 40);
    expect(m.edit.crop.size.width, closeTo(was.width, 1e-9), reason: 'the middle moves the box');
    m.commit('Cắt khung', m.edit.copy(crop: const Rect.fromLTWH(.4, 0, .1, .05)));
    await settle(t);
    await creep(box().bottomRight, Offset.fromDirection(.785, t.getSize(find.byType(CropFrame)).longestSide / 200), 50);
    expect(t.takeException(), isNull);
    expect(m.edit.crop.right, greaterThan(.55), reason: 'even the smallest box can be taken by its corner');

    await tap(t, 'Chữ');
    m.commit('Thêm chữ', m.edit.copy(crop: Edit.empty.crop, captions: const [Caption('Một', pos: Offset(.5, .3)), Caption('Hai', pos: Offset(.5, .7))]));
    r.refresh(() => r.caption = 0);
    await settle(t);
    final w = t.getRect(find.byType(CaptionStage));
    await creep(Offset(w.center.dx, w.top + w.height * .7), Offset(0, -w.height / 200), 60);
    expect((m.edit.captions[0].pos.dy, m.edit.captions[1].pos.dy < .6), (.3, true), reason: 'the words under the finger move, not the ones chosen before');

    r.refresh(() => r.bench = Bench.film);
    await settle(t);
    final steps = m.steps.length, film = m.edit.film, rack = t.getRect(find.byType(FilmRack));
    final g = await t.startGesture(rack.center);
    for (var i = 0; i < 40; i++) {
      await g.moveBy(Offset(Words.rtl ? 8 : -8, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t);
    expect(m.edit.film, isNot(film));
    expect(m.steps.length, steps + 1, reason: 'however many films went by');
    m.undo();
    await settle(t);
    expect(m.edit.film, film);
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('a quick flick turns the page', (t) async {
    await open(t);
    Navigator.push(t.element(find.byType(Home)), Lift(Viewer(ids: [for (final p in lib.photos) p.id], start: lib.photos[1].id))).ignore();
    await settle(t, 12);
    for (final (step, page) in [(-45.0, 2), (45.0, 1)]) {
      final g = await t.startGesture(t.getCenter(find.byType(PageView)));
      for (var i = 1; i <= 6; i++) {
        await g.moveBy(Offset(Words.rtl ? -step : step, 0), timeStamp: Duration(milliseconds: 16 * i));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up(timeStamp: const Duration(milliseconds: 100));
      await settle(t, 10);
      expect(t.widget<Still>(find.byType(Still).hitTestable()).p.id, lib.photos[page].id);
    }
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('words on a board move, not the picture behind them', (t) async {
    await open(t);
    final media = lib.photos[1].media;
    final l = [Layer(1, LayerKind.media, media: media, w: 1, h: 16 / 9), const Layer(2, LayerKind.text, text: 'Hai', pos: Offset(.5, .5), w: .6, h: .16)];
    Navigator.push(t.element(find.byType(Home)), Lift(BoardRoom(board: Board(movie: true, ratio: 9 / 16, scenes: [Scene(layers: l)])))).ignore();
    await settle(t, 12);
    Board b() => (t.state(find.byType(BoardRoom)) as dynamic).b as Board;
    final paper = t.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == 'BoardPainter'));
    final g = await t.startGesture(paper.center);
    for (var i = 0; i < 40; i++) {
      await g.moveBy(const Offset(0, -1.5));
      await t.pump(const Duration(milliseconds: 8));
    }
    await g.up();
    await settle(t);
    final now = b().scenes.first.layers;
    expect(now[0].pos, const Offset(.5, .5));
    expect(now[1].pos.dy, lessThan(.47));
    await tap(t, 'Đưa lên');
    expect((t.state(find.byType(BoardRoom)) as dynamic).b, same(b()), reason: 'the top layer goes no higher');
    await tap(t, 'Hoàn tác');
    expect(b().scenes.first.layers[1].pos.dy, .5, reason: 'one step back is the drag, not an empty step');
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('unfinished work is thrown away only when told to', (t) async {
    await open(t);
    final p = lib.photos[1], draft = File(lib.pathOf('draft_${p.id}.json'));
    draft.writeAsStringSync('{"edit":{}}');
    Future<void> enter() async {
      await t.tap(find.text(tr('Tráng màu')));
      await settle(t, 14);
      expect(find.text(tr('Làm tiếp?')), findsOneWidget);
    }

    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await settle(t);
    await t.tap(find.byKey(ValueKey(p.id)));
    await settle(t, 10);
    await enter();
    await t.tapAt(const Offset(10, 10));
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t, 14);
    expect(draft.existsSync(), isTrue, reason: 'walking past the question is not a no');
    await enter();
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).first);
    await settle(t, 14);
    expect(draft.existsSync(), isFalse);
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('create menu, quick look, tool order, film page into the editor', (t) async {
    await open(t);
    await tap(t, 'Tạo mới');
    await snap(t, 'create');
    await t.tap(find.text(tr('Dựng phim')));
    await settle(t);
    expect(find.text(tr('Chọn tối đa 5 tấm')), findsOneWidget);
    await snap(t, 'create_pick');
    await t.tapAt(const Offset(200, 40));
    await settle(t);

    await Scrollable.ensureVisible(t.element(find.byKey(ValueKey(lib.photos[1].id), skipOffstage: false)), alignment: .4);
    await settle(t);
    await t.longPress(find.byKey(ValueKey(lib.photos[1].id)));
    await settle(t);
    await t.longPress(find.byKey(ValueKey(lib.photos[2].id)));
    await settle(t, 10);
    await snap(t, 'peek');
    await t.tapAt(t.getCenter(find.byType(AspectRatio).last));
    await settle(t);
    expect(find.text(tr('Đã khoanh 1 tấm')), findsOneWidget);
    await t.tap(find.text(tr('Bỏ khoanh')));
    await settle(t);

    lib.prefs.toolOrder = ['grain', 'hsl'];
    await tap(t, 'Kệ phim');
    await tap(t, 'Sắp xếp kệ phim');
    await t.scrollUntilVisible(find.text(tr('Hạt')), 200, scrollable: find.byType(Scrollable).last);
    await settle(t);
    await settle(t);
    await snap(t, 'organise_tools');
    expect(t.getTopLeft(find.text(tr('Hạt'))).dy, lessThan(t.getTopLeft(find.text(tr('Từng màu'), skipOffstage: false)).dy));
    await snap(t, 'organise_tools');
    await tap(t, 'Quay lại');

    await t.tap(find.text(tr('Xem mẫu')));
    await settle(t);
    for (var i = 0; i < 2; i++) {
      // Twice: the sample picture may arrive in between and push the button away.
      await t.scrollUntilVisible(find.text(tr('Tráng một tấm bằng cuộn này')), 160, scrollable: find.descendant(of: find.byType(FilmPage), matching: find.byType(Scrollable)).first);
      await settle(t);
    }
    await t.tap(find.text(tr('Tráng một tấm bằng cuộn này')));
    await settle(t);
    await snap(t, 'film_pick');
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 50)));

  testWidgets('posting hands prints and words to the chosen app', (t) async {
    final calls = <MethodCall>[];
    var takes = true;
    final icon = await t.runAsync(() => File('test/fixtures/photo1.jpg').readAsBytes());
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('hien/phone'), (c) async {
      if (c.method == 'networks') return {'com.instagram.barcelona': icon, 'com.instagram.android': icon};
      if (c.method == 'send') calls.add(c);
      return c.method == 'send' ? takes : null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('hien/phone'), null));
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(t);
    final week = Prompt.weekOf(DateTime.now());
    Navigator.push(t.element(find.byType(CustomScrollView).first), Lift(PublishRoom(lib.photos.take(2).toList(), week: week))).ignore();
    await settle(t, 10);
    final gap = t.getCenter(find.text(tr('Threads'))).dx - t.getCenter(find.text(tr('Instagram'))).dx;
    expect(Words.rtl ? -gap : gap, greaterThan(0));
    await t.enterText(find.byType(TextField), 'Chiều nay');
    const keys = 275.0;
    t.view.viewInsets = const FakeViewPadding(bottom: keys * 2);
    await settle(t, 10);
    await snap(t, 'publish_typing');
    final above = t.view.physicalSize.height / 2 - keys;
    expect(t.getBottomLeft(find.byType(TextField)).dy, lessThan(above), reason: 'the words stay above the keyboard');
    expect(t.getCenter(find.text('#$brand')).dy, lessThan(above), reason: 'and so do the tags');
    t.view.resetViewInsets();
    await settle(t, 10);
    await tap(t, 'Thêm thẻ #$brand');
    await snap(t, 'publish');
    takes = false;
    await tap(t, 'Đăng lên Threads');
    for (var i = 0; i < 20 && calls.isEmpty; i++) {
      await settle(t);
    }
    expect(lib.photos.where((p) => p.posted), isEmpty, reason: 'the app refused them');
    takes = true;
    await tap(t, 'Đăng lên Instagram');
    await settle(t, 10);
    expect(calls, hasLength(2));
    final a = calls.last.arguments as Map;
    expect((a['to'], a['mime'], a['text']), ('com.instagram.android', 'image/jpeg', 'Chiều nay #$brand'));
    expect([for (final f in a['files'] as List) File(f as String).existsSync()], [true, true]);
    expect(copied, 'Chiều nay #$brand');
    expect(lib.photos.where((p) => p.posted), hasLength(2));
    expect(lib.prefs.answers, [week]);
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 50)));
}
