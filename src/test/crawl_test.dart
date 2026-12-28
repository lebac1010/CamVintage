import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/main.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/camera.dart';
import 'package:hien/ui/screens/develop.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/screens/publish.dart';
import 'package:hien/ui/screens/shelf.dart';
import 'package:hien/ui/screens/viewer.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/widgets/parts.dart';

import 'harness.dart';

/// Presses every button there is, and every button those lead to. Nothing may throw, overflow or strand the person.
/// [only] picks some rooms, so several can run side by side: see tool/crawl.sh. Long, so a plain `flutter test` leaves it out.
String only = const String.fromEnvironment('ROOM');

void main() {
  setUpAll(prepare);

  /// What a finger can press on the topmost layer.
  List<Element> buttons() {
    final all = find
        .byWidgetPredicate((w) =>
            (w is Press && w.onTap != null) || (w is ButtonStyleButton && w.onPressed != null) || (w is SwitchListTile && w.onChanged != null) || (w is ListTile && w.onTap != null))
        .hitTestable()
        .evaluate();
    return [for (final e in all) if (ModalRoute.of(e)?.isCurrent ?? true) e];
  }

  String nameOf(Element e) {
    if (e.widget case Press(:final label?)) return label;
    var s = '';
    void look(Element x) {
      if (s.isEmpty && x.widget is RichText) s = (x.widget as RichText).text.toPlainText();
      x.visitChildren(look);
    }

    look(e);
    return s.isEmpty ? '${e.widget.runtimeType}' : s;
  }

  final rooms = <String, Widget? Function(Library)>{
    'table': (_) => null,
    'shelf': (_) => null,
    'post': (_) => null,
    'me': (_) => null,
    'viewer': (l) => Viewer(ids: [for (final p in l.photos) p.id], start: l.photos[1].id),
    'editor': (l) => EditorRoom(l.photos.firstWhere((p) => p.kind == Kind.photo).id),
    'film editor': (l) => EditorRoom(l.photos.firstWhere((p) => p.kind == Kind.video).id),
    'montage': (l) => BoardRoom(board: Board.slideshow([l.photos.firstWhere((p) => p.kind == Kind.video).media, for (final p in l.photos.where((p) => p.kind == Kind.photo).take(2)) p.media])),
    'collage': (l) => BoardRoom(board: Board.collage([for (final p in l.photos.where((p) => p.kind == Kind.photo).take(3)) p.media])),
    'empty board': (_) => BoardRoom(board: Board(scenes: [Scene()])),
    'publish': (l) => PublishRoom([l.photos[1], l.photos[2]], week: 3),
    'film page': (_) => FilmPage(films.first),
    'develop': (_) => const DevelopRoom(),
    'camera': (_) => const CameraRoom(),
  };
  const tabs = {'table': 'Bàn soi', 'shelf': 'Kệ phim', 'post': 'Đăng', 'me': 'Tôi'};

  for (final MapEntry(key: name, value: make) in rooms.entries) {
    if (only.isNotEmpty && !only.split(',').contains(name)) continue;
    testWidgets('every button: $name', (t) async {
      final wrong = <String>[], done = <String>{};
      final report = FlutterError.onError;
      String now = '';
      FlutterError.onError = (d) => wrong.add('$now: ${d.exceptionAsString().split('\n').first} ${'${d.stack}'.split('\n').where((l) => l.contains('package:hien')).take(2).join(' < ')}');
      // Nothing leaves the test machine: the other side answers with nothing.
      for (final c in ['hien/phone', 'dev.fluttercommunity.plus/share', 'gal', 'plugins.flutter.io/url_launcher']) {
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
      }
      await open(t, photos: 4);
      await t.runAsync(() async {
        await lib.add('test/fixtures/clip.mp4');
        await lib.add('test/fixtures/photo1.jpg', edit: const Edit(film: 'xoai'), sealed: name == 'develop');
        await lib.addBoard(Board.collage([lib.photos.last.media]));
        lib.firstPages();
        if (name == 'me') lib.sent([lib.photos.first.id], week: 2);
      });
      lib.clipboard = const Edit(film: 'lua');
      final hub = t.element(find.byType(Hub));
      final nav = Navigator.of(hub);

      Future<void> enter() async {
        nav.popUntil((r) => r.isFirst);
        await settle(t, 3);
        if (make(lib) case final w?) {
          nav.push(Lift(w)).ignore();
          await settle(t, 8);
        } else {
          final dock = find.descendant(of: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Dock'), matching: find.bySemanticsLabel(tr(tabs[name]!)));
          if (dock.evaluate().isNotEmpty) await t.tap(dock.first);
          await settle(t, 3);
        }
      }

      Future<void> press(List<String> path) async {
        if (const bool.fromEnvironment('TRACE')) debugPrint('PRESS ${path.join(' > ')}');
        await enter();
        for (final (i, step) in path.indexed) {
          final here = [for (final e in buttons()) if (nameOf(e) == step) e];
          if (here.isEmpty) return;
          now = path.take(i + 1).join(' > ');
          await t.tapAt(t.getCenter(find.byElementPredicate((e) => e == here.first)), pointer: 7);
          await settle(t, i == path.length - 1 ? 5 : 4);
        }
        final next = {for (final e in buttons()) nameOf(e)};
        // Two steps deep, and the same place is walked only once.
        if (path.length < 3 && !const {'Quay lại', 'Đóng', 'Đóng máy ảnh'}.contains(path.last)) {
          for (final n in next) {
            if (done.add(n)) await press([...path, n]);
          }
        }
      }

      await enter();
      final first = {for (final e in buttons()) nameOf(e)};
      done.addAll(first);
      for (final n in first) {
        await press([n]);
      }
      debugPrint('CRAWL $name: ${done.length} buttons, ${wrong.length} wrong');
      for (final w in wrong.toSet()) {
        debugPrint('CRAWL WRONG $name: $w');
      }
      FlutterError.onError = report;
      nav.popUntil((r) => r.isFirst);
      await settle(t, 6);
      await leave(t);
      expect(wrong, isEmpty);
    }, skip: only.isEmpty, timeout: const Timeout(Duration(minutes: 8)));
  }
}
