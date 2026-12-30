import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/clip.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/camera.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/widgets/parts.dart';
import 'package:hien/ui/words.dart' show Words, upper;

import '../../test/fake_codecs.dart';
import '../../test/kit.dart' show canvas;
import '../../test/harness.dart' show prepare, settle, tr;

/// The app itself, photographed for the App Store at the exact size of each device. See tool/store/make.sh.
/// PICS is a folder of photographs named by number; OUT is where the screens go.
const pics = String.fromEnvironment('PICS'), out = String.fromEnvironment('OUT');
String device = 'phone', only = '';

/// Points, scale, and what the system keeps: top, right, bottom.
const devices = {
  'phone': (440.0, 956.0, 3.0, 62.0, 0.0, 34.0),
  'pad': (1032.0, 1376.0, 2.0, 32.0, 0.0, 20.0),
  'duo_out': (466.0, 678.0, 3.0, 0.0, 84.0, 21.0),
  'duo_in': (669.0, 951.0, 3.0, 30.0, 0.0, 21.0),
};
final root = GlobalKey();
late Library lib;

Future<void> save(ui.Image im, String name) async {
  final b = await im.toByteData(format: ui.ImageByteFormat.png);
  File('$out/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(b!.buffer.asUint8List());
  im.dispose();
}

Future<void> snap(WidgetTester t, String name) async {
  expect(t.takeException(), isNull);
  final b = root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async => save(await b.toImage(pixelRatio: devices[device]!.$3), '$device/$name'));
}

/// A viewfinder that looks at a photograph.
class Still extends CameraPlatform {
  Still(this.view);
  final ui.Image view;
  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(name: 'back', lensDirection: CameraLensDirection.back, sensorOrientation: 90),
        CameraDescription(name: 'front', lensDirection: CameraLensDirection.front, sensorOrientation: 90),
      ];
  @override
  Future<int> createCamera(CameraDescription d, ResolutionPreset? p, {bool enableAudio = false}) async => 1;
  @override
  Future<int> createCameraWithSettings(CameraDescription d, MediaSettings s) async => 1;
  @override
  Future<void> initializeCamera(int id, {ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown}) async {}
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int id) => Stream.value(const CameraInitializedEvent(1, 4032, 3024, ExposureMode.auto, true, FocusMode.auto, true));
  @override
  Stream<CameraErrorEvent> onCameraError(int id) => StreamController<Never>().stream;
  @override
  Stream<CameraClosingEvent> onCameraClosing(int id) => StreamController<Never>().stream;
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() => StreamController<Never>().stream;
  @override
  Future<double> getMinZoomLevel(int id) async => 1;
  @override
  Future<double> getMaxZoomLevel(int id) async => 10;
  @override
  Future<double> getMinExposureOffset(int id) async => -2;
  @override
  Future<double> getMaxExposureOffset(int id) async => 2;
  @override
  Future<double> getExposureOffsetStepSize(int id) async => .1;
  @override
  Future<void> setFlashMode(int id, FlashMode m) async {}
  @override
  Future<void> setZoomLevel(int id, double z) async {}
  @override
  Future<void> lockCaptureOrientation(int id, DeviceOrientation o) async {}
  @override
  Future<void> setExposurePoint(int id, Point<double>? p) async {}
  @override
  Future<void> setFocusPoint(int id, Point<double>? p) async {}
  @override
  Widget buildPreview(int id) => RawImage(image: view, fit: BoxFit.cover);
  @override
  Future<void> dispose(int id) async {}
}

/// A film whose every frame is one photograph.
class Film845 extends FakeCodecs {
  Film845(this.view);
  final ui.Image view;
  @override
  Future<Probe> probe(String path) async => const Probe(Size(1080, 1920), 6, 30, true);
  @override
  Future<ui.Image> frame(int id, double s) async {
    final r = ui.PictureRecorder(), w = view.width * .9, h = view.height * .9;
    // The camera drifts a little, so the strip is not six times the same.
    ui.Canvas(r).drawImageRect(view, Rect.fromLTWH(view.width * .1 * s / 6, view.height * .05, w, h), const Rect.fromLTWH(0, 0, 1080, 1920), Paint()..filterQuality = FilterQuality.medium);
    return r.endRecording().toImage(1080, 1920);
  }
}

Future<ui.Image> picture(int n, {int side = 2400}) async => Lab.I.picture(await File('$pics/$n.jpg').readAsBytes(), longSide: side);

const five = [Color(0xFFE5342B), Color(0xFFF58A1F), Color(0xFFFFC928), Color(0xFF1FA67A), Color(0xFF2C7BE0)];

void house(Canvas c) {
  c.drawColor(const Color(0xFF141011), BlendMode.src);
  for (var i = 0; i < 5; i++) {
    c.drawRect(Rect.fromLTWH(0, 262 + i * 27.6, 924, 27.6), Paint()..color = five[i]);
  }
  for (final x in [0.0, 462.0, 924.0]) {
    final p = Finish.text('RETRO\nREEL', 122, const Color(0xFFF8F3EA));
    p.paint(c, Offset(x - p.width / 2, 133 - p.height / 2));
  }
}

class House extends CustomPainter {
  House(this.label);
  final ui.Image label;
  @override
  void paint(Canvas canvas, Size size) {
    final s = Lab.I.canister.fragmentShader();
    Uniforms(s)
      ..all([size.width, size.height, -.12, .16, 0, 0, 0, 1])
      ..color(const Color(0xFF6E3A22));
    s.setImageSampler(0, label, filterQuality: FilterQuality.medium);
    canvas.drawRect(Offset.zero & size, Paint()..shader = s);
  }

  @override
  bool shouldRepaint(House o) => false;
}

Future<void> open(WidgetTester t, List<(int, Edit)> photos, {List<(int, Edit)> sealed = const [], String film = 'xoai'}) async {
  final (w, h, k, top, right, bottom) = devices[device]!;
  t.view.physicalSize = Size(w * k, h * k);
  t.view.devicePixelRatio = k;
  t.view.padding = FakeViewPadding(top: top * k, right: right * k, bottom: bottom * k);
  addTearDown(t.view.reset);
  await t.runAsync(() async {
    lib = Library(await Directory.systemTemp.createTemp('hien_store'));
    await lib.load();
    lib.prefs
      ..welcomed = true
      ..tongue = 'en'
      ..film = film
      ..badges = false;
    for (final (n, e) in photos) {
      await lib.add('$pics/$n.jpg', edit: e, shot: DateTime(1998, 7, 14, 16, 30));
    }
    for (final (n, e) in sealed) {
      await lib.add('$pics/$n.jpg', edit: e, sealed: true);
    }
  });
  await t.pumpWidget(RepaintBoundary(key: root, child: HienApp(library: lib)));
  await settle(t, 14);
}

Future<void> go(WidgetTester t, Widget w) async {
  Navigator.push(t.element(find.byType(Hub, skipOffstage: false)), Lift(w)).ignore();
  await settle(t, 22);
}

Future<void> close(WidgetTester t) async {
  await settle(t, 6);
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.bySemanticsLabel(tr(label));
  await t.ensureVisible(f.first);
  await t.pump(const Duration(milliseconds: 60));
  await t.tap(f.first, warnIfMissed: false);
  await settle(t, 16);
}

EditorState ed(WidgetTester t) => t.state<EditorState>(find.byType(EditorRoom).last);

void main() {
  setUpAll(prepare);
  void part(String name, Future<void> Function(WidgetTester) f) {
    if (only == '' || only == name) testWidgets(name, f, timeout: const Timeout(Duration(minutes: 4)));
  }

  const table = [
    (408, Edit(film: 'hang-ma')), (1072, Edit(film: 'album-ba')), (639, Edit(film: 'phuong')),
    (548, Edit(film: 'nha')), (669, Edit(film: 'cat')), (797, Edit(film: 'neon')),
    (859, Edit(film: 'hang-ma')), (645, Edit(film: 'chieu-bong')), (1011, Edit(film: 'via-he')),
    (660, Edit(film: 'cot-den')), (428, Edit(film: 'xoai')), (65, Edit(film: 'xoai')),
  ];

  part('camera', (t) async {
    await open(t, [table[9], table[10]], film: 'xoai');
    for (final (n, film) in [(65, 'xoai'), (1011, 'via-he'), (428, 'xoai')]) {
      late ui.Image v;
      await t.runAsync(() async {
        final p = await Lab.I.open('$pics/$n.jpg', longSide: 2000);
        v = await Lab.I.render(p, Edit(film: film));
      });
      CameraPlatform.instance = Still(v);
      lib.prefs.film = film;
      await go(t, const CameraRoom());
      await snap(t, 'camera_$n');
      Navigator.of(t.element(find.byType(CameraRoom))).pop();
      await settle(t, 10);
    }
    await close(t);
  });

  part('table', (t) async {
    await open(t, table, film: 'xoai');
    await snap(t, 'home');
    await t.drag(find.byType(CustomScrollView).first, Offset(0, device == 'pad' ? -300 : -330));
    await settle(t, 12);
    await snap(t, 'table');
    await tap(t, 'Kệ phim');
    await snap(t, 'shelf');
    await t.drag(find.byType(FilmRack).first, const Offset(-150, 0));
    await settle(t, 12);
    await snap(t, 'shelf2');
    await close(t);
  });

  part('film', (t) async {
    await open(t, const [(1011, Edit(film: 'xoai')), (859, Edit(film: 'phuong')), (669, Edit(film: 'chieu-bong'))]);
    for (final (i, n) in [(2, '1011'), (1, '859'), (0, '669')]) {
      await go(t, EditorRoom(lib.photos[i].id));
      await snap(t, 'film_$n');
      if (n != '669') {
        ed(t).bench = Bench.light;
        // ignore: invalid_use_of_protected_member
        ed(t).setState(() {});
        await settle(t, 6);
        if (find.bySemanticsLabel(tr('Từng màu')).evaluate().isNotEmpty) await tap(t, 'Từng màu');
        await snap(t, 'color_$n');
      }
      Navigator.of(t.element(find.byType(EditorRoom))).pop();
      await settle(t, 10);
    }
    await close(t);
  });

  part('leaks', (t) async {
    await open(t, const [
      (1011, Edit(film: 'phuong', leak: Leak.band, leakAmount: 1, leakSeed: .2, dust: .3, scratch: .2, stamp: true)),
      (645, Edit(film: 'phuong', leak: Leak.corner, leakAmount: .9, stamp: true, dust: .3)),
      (548, Edit(film: 'nha', leak: Leak.side, leakAmount: .8, stamp: true)),
    ]);
    for (final (i, n) in [(2, '1011'), (1, '645'), (0, '548')]) {
      await go(t, EditorRoom(lib.photos[i].id));
      ed(t).bench = Bench.fx;
      // ignore: invalid_use_of_protected_member
      ed(t).setState(() {});
      await settle(t, 6);
      await t.tap(find.text(tr('Ánh sáng lọt')).first);
      await settle(t, 14);
      await snap(t, 'leak_$n');
      Navigator.of(t.element(find.byType(EditorRoom))).pop();
      await settle(t, 10);
    }
    await close(t);
  });

  part('sealed', (t) async {
    await open(t, table.take(6).toList(), sealed: const [(797, Edit(film: 'neon')), (1011, Edit(film: 'via-he')), (65, Edit(film: 'xoai'))]);
    await snap(t, 'sealed');
    await t.tap(find.text(tr('Tráng cuộn')));
    for (var i = 0; i < 9; i++) {
      await settle(t, 8);
      await snap(t, 'develop_$i');
    }
    await close(t);
  });

  part('video', (t) async {
    late ui.Image v;
    await t.runAsync(() async => v = await picture(845, side: 2600));
    Codecs.I = Film845(v);
    for (final (fx, name) in [(Fx.vhs, 'vhs'), (Fx.reel8, 'reel8')]) {
      await open(t, const []);
      late String id;
      await t.runAsync(() async => id = (await lib.add('test/fixtures/clip.mp4', edit: Edit(film: 'hoi-cho', fx: fx, fxAmount: .9), clip: Cut(end: 6, length: 6))).id);
      await settle(t);
      await go(t, EditorRoom(id));
      ed(t).bench = Bench.time;
      // ignore: invalid_use_of_protected_member
      ed(t).setState(() {});
      await settle(t, 12);
      await snap(t, 'video_$name');
      await close(t);
    }
    Codecs.I = FakeCodecs();
  });

  part('collage', (t) async {
    await open(t, const [(408, Edit(film: 'hang-ma')), (859, Edit(film: 'hang-ma')), (639, Edit(film: 'phuong')), (1011, Edit(film: 'via-he')), (645, Edit(film: 'xoai'))]);
    await go(t, BoardRoom(board: Board.collage([for (final p in lib.photos.take(4)) p.media])));
    await snap(t, 'collage');
    await tap(t, 'Khung, mẫu và nền');
    await snap(t, 'collage_layout');
    await close(t);
  });

  /// What the posters are made of: prints and canisters on nothing.
  part('props', (t) async {
    if (device != 'phone') return;
    Words.use('en', const []);
    Film.say = tr;
    Film.big = upper;
    await t.runAsync(() async {
      for (final (n, name, e) in [
        (65, 'instant_65', Edit(film: 'xoai', frame: Frame.instant)),
        (1011, 'instant_1011', Edit(film: 'via-he', frame: Frame.instant)),
        (859, 'instant_859', Edit(film: 'hang-ma', frame: Frame.instant)),
        (797, 'instant_797', const Edit(film: 'neon', frame: Frame.instant)),
        (639, 'instant_639', Edit(film: 'phuong', frame: Frame.instant)),
        (797, 'print_797', Edit(film: 'neon')),
        (1011, 'print_1011', Edit(film: 'via-he')),
        (859, 'print_859', Edit(film: 'hang-ma')),
        (1011, 'leak_1011', Edit(film: 'phuong', leak: Leak.band, leakAmount: 1, leakSeed: .2, dust: .3, stamp: true)),
        (65, 'print_65', Edit(film: 'xoai')),
        for (final (n, f) in [(646, 'xoai'), (1011, 'via-he'), (859, 'hang-ma'), (639, 'phuong'), (797, 'neon'), (428, 'xoai'), (408, 'hang-ma'), (645, 'chieu-bong'), (65, 'xoai'), (669, 'cat'), (548, 'nha'), (660, 'cot-den')])
          (n, 'photo_$n', Edit(film: f)),
      ]) {
        final p = await Lab.I.open('$pics/$n.jpg', longSide: 2000);
        await save(await Lab.I.render(p, e, date: DateTime(1998, 7, 14)), 'props/$name');
        if (name.startsWith('print')) await save(await Lab.I.render(p, const Edit()), 'props/plain_$n');
      }
    });
    t.view.physicalSize = const Size(1400, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // The house roll: black, with the five colours of the icon.
    final label = await t.runAsync(() => canvas(924, 400, house)), k = GlobalKey();
    await t.pumpWidget(Center(child: RepaintBoundary(key: k, child: SizedBox(width: 1400, height: 1400, child: CustomPaint(painter: House(label!))))));
    await t.runAsync(() async => save(await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(), 'props/can_house_0'));
    for (final (id, yaw, pull) in [('xoai', -.2, .5), ('hang-ma', -.2, 0.0), ('via-he', -.2, 0.0), ('cot-den', -.2, .5), ('phuong', -.2, 0.0), ('neon', -.2, 0.0), ('muoi', -.2, 0.0), ('sen', -.2, 0.0), ('xoai', -.2, 0.0), ('hang-ma', -.2, .8), ('than', -.2, 0.0), ('cot-den', -.2, 0.0)]) {
      final k = GlobalKey();
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Center(child: RepaintBoundary(key: k, child: SizedBox(width: 1400, height: 1400, child: Canister(Film.byId(id)!, yaw: yaw, pull: pull)))))));
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() async => save(await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(), 'props/can_${id}_${(pull * 10).round()}'));
    }
  });
}
