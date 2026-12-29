import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/domain/prompts.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/screens/publish.dart';
import 'package:hien/ui/screens/camera.dart';
import 'package:hien/ui/screens/export.dart';
import 'package:hien/ui/screens/home.dart';
import 'package:hien/ui/screens/shelf.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/widgets/parts.dart';

import 'harness.dart';

final brand = tongue == 'vi' ? 'hiện' : 'hien';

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
  }, timeout: const Timeout(Duration(seconds: 40)));

  testWidgets('home, select, shelf, wall', (t) async {
    await open(t);
    await settle(t, 10);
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
  }, timeout: const Timeout(Duration(seconds: 40)));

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
  }, timeout: const Timeout(Duration(seconds: 40)));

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
  }, timeout: const Timeout(Duration(seconds: 40)));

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
  }, timeout: const Timeout(Duration(seconds: 40)));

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
