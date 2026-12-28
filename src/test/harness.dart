import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart';
import 'package:hien/ui/words.dart' hide Text;

export 'package:hien/ui/words.dart' show tr, Words;

import 'fake_codecs.dart';
import 'kit.dart';

/// The whole suite walks the app in any language: flutter test --dart-define=TONGUE=vi
String tongue = const String.fromEnvironment('TONGUE', defaultValue: 'en');

/// Narrow phones: flutter test --dart-define=WIDE=360
const _wide = int.fromEnvironment('WIDE', defaultValue: 412);

/// A phone has fonts for every script; the test machine has to be handed them.
const _fonts = {'ru': 'segoeui', 'tr': 'segoeui', 'ar': 'segoeui', 'hi': 'Nirmala', 'th': 'LeelawUI', 'my': 'mmrtext', 'ja': 'YuGothM', 'ko': 'malgun', 'zh': 'msyh'};
Future<void> _phoneFonts() async {
  final f = [for (final x in ['ttf', 'ttc']) File('C:/Windows/Fonts/${_fonts[tongue]}.$x')].where((f) => f.existsSync()).firstOrNull;
  if (f == null) return;
  await (FontLoader('phone')..addFont(f.readAsBytes().then(ByteData.sublistView))).load();
  Words.fonts = Finish.fonts = const ['phone'];
}

late Directory dir;
late Library lib;
final _root = GlobalKey();

Future<void> settle(WidgetTester t, [int rounds = 6]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 160));
  }
}

/// Sentences that touch the edge of the screen. What scrolls sideways or sits on a picture may.
List<String> tight(WidgetTester t) {
  final wide = t.view.physicalSize.width / t.view.devicePixelRatio, out = <String>[];
  for (final e in find.byType(RichText).hitTestable().evaluate()) {
    final p = e.renderObject! as RenderParagraph, s = p.text.toPlainText();
    var sideways = false;
    e.visitAncestorElements((a) {
      if (a.widget case Scrollable(:final axisDirection)) sideways |= axisDirectionToAxis(axisDirection) == Axis.horizontal;
      return !sideways;
    });
    if (sideways || !s.contains(' ')) continue;
    for (final b in p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: s.length))) {
      final l = p.localToGlobal(Offset(b.left, b.top)).dx, r = p.localToGlobal(Offset(b.right, b.top)).dx;
      if (l < 6 || r > wide - 6) {
        out.add('"$s" ${l.round()}..${r.round()} of ${wide.round()}');
        break;
      }
    }
  }
  return out;
}

Future<void> snap(WidgetTester t, String name) async {
  expect(tight(t), isEmpty, reason: '$name: words against the edge');
  final b = _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await b.toImage(pixelRatio: 1.6);
    await shot(im, tongue == 'en' ? 'ui_$name' : '${tongue}_$name');
    debugPrint('shot $name');
    im.dispose();
  });
}

Future<void> open(WidgetTester t, {int photos = 8, bool welcomed = true}) async {
  t.view.physicalSize = const ui.Size(_wide * 2, 892 * 2);
  t.view.devicePixelRatio = 2;
  t.view.padding = const FakeViewPadding(top: 60, bottom: 40);
  addTearDown(t.view.reset);
  await t.runAsync(() async {
    dir = await Directory.systemTemp.createTemp('hien_ui');
    lib = Library(dir);
    await lib.load();
    lib.prefs.welcomed = welcomed;
    lib.prefs.tongue = tongue;
    const looks = ['via-he', 'xoai', 'than', 'neon', 'ccd', 'phuong', 'lua', 'tem-phieu'];
    for (var i = 0; i < photos; i++) {
      await lib.add('test/fixtures/photo${i % 3 + 1}.jpg', edit: Edit(film: looks[i % 8]));
    }
  });
  debugPrint('mounted');
  await t.pumpWidget(RepaintBoundary(key: _root, child: HienApp(library: lib)));
  await settle(t);
}

/// Leaves nothing running: unmounts, lets pending saves land, removes the folder.
Future<void> leave(WidgetTester t) async {
  expect(Words.missing, isEmpty, reason: 'sentences without a translation into $tongue');
  await settle(t, 16); // Writes begun in test time only move on between pumps.
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
  await t.runAsync(() async {
    await lib.save();
    await Future.delayed(const Duration(milliseconds: 80));
    try {
      await dir.delete(recursive: true);
    } on FileSystemException catch (_) {}
  });
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.bySemanticsLabel(tr(label));
  if (f.evaluate().isEmpty) throw StateError('nothing on screen is labelled "${tr(label)}"');
  await t.ensureVisible(f.first);
  await t.pump(const Duration(milliseconds: 60));
  await t.tap(f.first, warnIfMissed: false);
  await settle(t);
}

Future<void> prepare() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Codecs.I = FakeCodecs();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final n in ['method', 'accelerometer', 'gyroscope', 'user_accel', 'magnetometer']) {
      m.setMockMethodCallHandler(MethodChannel('dev.fluttercommunity.plus/sensors/$n'), (_) async => null);
    }
    await loadFonts();
    await _phoneFonts();
    await Lab.load();
}
