import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/clip.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/main.dart';

import 'harness.dart';

Future<void> go(WidgetTester t, Widget w) async {
  Navigator.push(t.element(find.byType(Hub, skipOffstage: false)), Lift(w)).ignore();
  await settle(t, 14);
}

void main() {
  setUpAll(prepare);

  testWidgets('collage', (t) async {
    await open(t);
    final b = Board.collage([for (final p in lib.photos.take(4)) p.media]);
    await go(t, BoardRoom(board: b));
    await snap(t, 'collage');
    final table = t.getRect(find.descendant(of: find.byType(BoardRoom), matching: find.byType(AspectRatio)).first);
    await t.tapAt(table.topLeft + Offset(table.width * .3, table.height * .3));
    await settle(t);
    expect(find.text(tr('Độ mờ')), findsWidgets, reason: 'the touched layer shows its tools');
    await snap(t, 'collage_layer');
    await tap(t, 'Khung, mẫu và nền');
    await snap(t, 'collage_layout');
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('montage', (t) async {
    await open(t);
    final b = Board.slideshow([for (final p in lib.photos.take(3)) p.media]);
    await go(t, BoardRoom(board: b));
    await snap(t, 'montage');
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('video', (t) async {
    await open(t);
    late String id;
    await t.runAsync(() async => id = (await lib.add('test/fixtures/clip.mp4', edit: const Edit(film: 'neon'), clip: Cut(end: 4, length: 4).pace(1, 2, .5))).id);
    await settle(t);
    await go(t, EditorRoom(id));
    await snap(t, 'video_film');
    await t.drag(find.bySemanticsLabel(tr('Cọ')).first, Offset(Words.rtl ? 400 : -400, 0));
    await settle(t);
    await tap(t, 'Thời gian');
    await snap(t, 'video_time');
    await leave(t);
  }, timeout: const Timeout(Duration(seconds: 120)));
  test('scope exists', () => expect(Scope, isNotNull));
}
