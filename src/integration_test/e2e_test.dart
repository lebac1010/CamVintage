import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart' show availableCameras;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/data/phone.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/domain/prompts.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';
import 'package:hien/main.dart' as app;
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/screens/publish.dart';
import 'package:hien/ui/screens/shelf.dart';
import 'package:hien/ui/screens/viewer.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/widgets/parts.dart';
import 'package:hien/ui/words.dart' show Words, tr;
import 'package:integration_test/integration_test.dart';

/// Runs on a phone or emulator for real. Files come from `adb push`; see tool/e2e.sh.
/// On an iPhone simulator the folder is one on the Mac; see tool/e2e_ios.sh.
const box = String.fromEnvironment('BOX', defaultValue: '/data/user/0/app.hienlab.hien/files/e2e');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  late Library lib;

  Future<void> wait(WidgetTester t, [int ms = 700]) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    await wait(t, 900);
    debugPrint('E2E-SHOT $name');
    // tool/e2e.sh leaves this file once the screen has been captured.
    final done = File('$box/$name.ok'), end = DateTime.now().add(const Duration(seconds: 25));
    while (!done.existsSync()) {
      if (DateTime.now().isAfter(end)) fail('nobody took the screenshot $name');
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, String what, [int s = 40]) async {
    final end = DateTime.now().add(Duration(seconds: s));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('waited too long for $what');
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> tap(WidgetTester t, Object what) async {
    final f = switch (what) { final Finder f => f, final String s => find.bySemanticsLabel(tr(s)), _ => throw ArgumentError(what) };
    await until(t, () => f.evaluate().isNotEmpty, '$what', 12);
    await t.tap(f.first, warnIfMissed: false);
    await wait(t);
  }

  BuildContext hub(WidgetTester t) => t.element(find.byType(app.Hub, skipOffstage: false));
  Future<void> go(WidgetTester t, Widget w) async {
    Navigator.push(hub(t), Lift(w)).ignore();
    await wait(t, 1200);
  }

  Future<void> home(WidgetTester t) async {
    Navigator.of(hub(t)).popUntil((r) => r.isFirst);
    await wait(t);
  }

  void step(String s) => debugPrint('E2E-STEP $s');

  testWidgets('the whole app, on a real device', (t) async {
    // iOS may switch accessibility on half way, and the framework's own handle would count as left behind by the test.
    t.platformDispatcher.semanticsEnabledTestValue = false;
    app.main();
    await until(t, () => find.byType(app.Hub).evaluate().isNotEmpty, 'the app');
    lib = hub(t).library;
    // flutter build ... --dart-define=TONGUE=ar walks the app in another language.
    lib.prefs.tongue = const String.fromEnvironment('TONGUE', defaultValue: 'en');
    lib.touch();
    await wait(t);

    step('welcome');
    if (!lib.prefs.welcomed) {
      await shot(t, '01_welcome');
      await tap(t, find.text(tr('Tiếp')));
      await shot(t, '02_first_film');
      await tap(t, find.text(tr('Tiếp')));
      await tap(t, find.text(tr('Bật đèn đỏ')));
    }

    step('import');
    for (final (f, film) in [('photo1.jpg', 'via-he'), ('photo2.jpg', 'lua'), ('photo3.jpg', 'xoai')]) {
      await lib.add('$box/$f', edit: Edit(film: film));
    }
    await shot(t, '03_home');

    step('live shader orientation');
    // Phones drawn by Skia (Android 9 and older) have no shader filter: the finder there shows the plain picture.
    if (!ui.ImageFilter.isShaderFilterSupported) {
      debugPrint('E2E-NOTE no live shader on this phone');
      await home(t);
    } else {
      final key = GlobalKey(), live = Lab.I.live.fragmentShader();
      Uniforms(live)
        ..all(const [0, 0])
        ..film(null, warmth: 0)
        ..all(const [0, 0]);
      Widget patch(int c) => Expanded(child: ColoredBox(color: Color(c), child: const SizedBox.expand()));
      final flag = Column(children: [
        Expanded(child: Row(textDirection: TextDirection.ltr, children: [patch(0xFFFF0000), patch(0xFF00FF00)])),
        patch(0xFF0000FF),
      ]);
      await go(t, Center(child: RepaintBoundary(key: key, child: ImageFiltered(imageFilter: ui.ImageFilter.shader(live), child: SizedBox.square(dimension: 240, child: flag)))));
      final im = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final px = (await im.toByteData())!;
      String at(int x, int y) {
        final o = (y * im.width + x) * 4, c = [for (var i = 0; i < 3; i++) px.getUint8(o + i)];
        return const ['red', 'green', 'blue'][c.indexOf(c.reduce((a, b) => a > b ? a : b))];
      }

      debugPrint('E2E-NOTE offscreen ${at(60, 60)} ${at(180, 60)} ${at(120, 180)}');
      expect([at(60, 60), at(180, 60), at(120, 180)], ['red', 'green', 'blue'], reason: 'the viewfinder must be upright');
      await shot(t, '03b_shader_probe');
      await home(t);
    }

    if (Platform.isAndroid) {
    step('faces');
    const lens = MethodChannel('hien/lens');
    Future<List<double>> faces(String f) async => ((await lens.invokeMethod<List<Object?>>('spot', {'file': '$box/$f'})) ?? const []).cast<double>();
    final face = await faces('photo2.jpg'); // A portrait.
    debugPrint('E2E-NOTE face $face');
    // The detector of Android 7 and 8 misses a head that is half turned away.
    final old = Platform.operatingSystemVersion.contains(RegExp(r'\b[78]\.'));
    if (!old || face.isNotEmpty) {
      expect(face, hasLength(4));
      expect(face[0], inInclusiveRange(.25, .8));
      expect(face[1], inInclusiveRange(.2, .75));
    }
    expect(await faces('photo3.jpg'), isEmpty, reason: 'a castle has no face');
    }

    // A simulator of an iPhone has no camera at all.
    final eyes = (await availableCameras()).isNotEmpty;
    Photo? shotVideo;
    if (eyes) {
    step('camera');
    await tap(t, 'Mở máy ảnh');
    await until(t, () => find.bySemanticsLabel(tr('Chụp')).evaluate().isNotEmpty, 'the camera', 20);
    await wait(t, 4000);
    await shot(t, '04_camera');
    final before = lib.photos.length;
    await tap(t, 'Chụp');
    await until(t, () => lib.photos.length == before + 1, 'the photo', 30);
    await shot(t, '05_after_photo');
    await tap(t, find.text(tr('Video')).last);
    await wait(t, 2500);
    await tap(t, 'Quay');
    await until(t, () => find.bySemanticsLabel(tr('Dừng quay')).evaluate().isNotEmpty, 'the recorder', 20);
    await wait(t, 1500);
    await shot(t, '06_recording');
    await tap(t, 'Dừng quay');
    await until(t, () => lib.photos.first.kind == Kind.video, 'the video', 40);
    await tap(t, 'Bù sáng, ISO, tốc độ, khóa nét');
    for (final d in ['Bù sáng', 'Độ ấm']) {
      await tap(t, find.text(tr(d)).first);
      await t.drag(find.byType(Ring), const Offset(-60, 0));
      await wait(t, 600);
      expect(t.widget<Ring>(find.byType(Ring)).value, isNot(0), reason: '$d must stay where the finger left it');
    }
    await shot(t, '06b_dials');
    shotVideo = lib.photos.first;
    expect(shotVideo.seconds, greaterThan(1.5));
    // The emulator's front lens allows manual exposure, its back lens does not.
    await tap(t, 'Đổi máy trước, sau');
    await wait(t, 3500);
    if (find.text(tr('ISO')).evaluate().isNotEmpty) {
      for (final d in ['ISO', 'Tốc độ chụp']) {
        await tap(t, find.text(tr(d)).first);
        final was = t.widget<Ring>(find.byType(Ring)).value;
        await t.drag(find.byType(Ring), const Offset(-70, 0));
        await wait(t, 600);
        expect(t.widget<Ring>(find.byType(Ring)).value, isNot(closeTo(was, 1e-6)), reason: '$d must stay where the finger left it');
      }
      await shot(t, '06c_manual');
      await tap(t, 'Về đo sáng tự động');
      expect(find.bySemanticsLabel(tr('Về đo sáng tự động')), findsNothing);
    } else {
      debugPrint('E2E-NOTE no manual exposure on this phone');
    }
    await tap(t, 'Đổi máy trước, sau');
    await wait(t, 3000);
    // Closing the camera mid-take keeps the take.
    await until(t, () => find.bySemanticsLabel(tr('Quay')).evaluate().isNotEmpty, 'the shutter', 20);
    await wait(t, 1500);
    final takes = lib.photos.length;
    await tap(t, 'Quay');
    await until(t, () => find.bySemanticsLabel(tr('Dừng quay')).evaluate().isNotEmpty, 'the second take', 20);
    await tap(t, 'Đóng máy ảnh');
    await until(t, () => lib.photos.length == takes + 1, 'the kept take', 30);
    await home(t);
    await shot(t, '07_home_after_camera');
    } else {
      step('no camera');
      await tap(t, 'Mở máy ảnh');
      await until(t, () => find.text(tr('Thử lại')).evaluate().isNotEmpty, 'the apology', 20);
      await shot(t, '04_camera_none');
      await home(t);
    }

    step('photo editor');
    final photo = lib.photos.firstWhere((p) => p.edit.film == 'xoai');
    await go(t, EditorRoom(photo.id));
    await wait(t, 1500);
    await shot(t, '08_edit_film');
    await tap(t, find.byIcon(Icons.science_outlined));
    await tap(t, find.text(tr('Đẩy sáng')));
    await shot(t, '08b_bath');
    await tap(t, find.text(tr('Đúng liều')));
    await tap(t, find.byIcon(Icons.science_outlined));
    await tap(t, 'Chỉnh');
    await shot(t, '09_edit_light');
    await tap(t, 'Cắt');
    await shot(t, '10_edit_crop');
    await tap(t, find.text(tr('1:1')));
    await tap(t, 'Hiệu ứng');
    await tap(t, find.text(tr('Băng VHS')));
    await shot(t, '11_edit_fx');
    await tap(t, find.text(tr('Xong')));
    await until(t, () => lib.byId(photo.id)!.edit.fx == Fx.vhs, 'the edit to be saved');
    expect(lib.byId(photo.id)!.aspect, closeTo(1, .02));
    await home(t);

    step('viewer and system gallery');
    await go(t, Viewer(ids: [for (final p in lib.photos) p.id], start: photo.id));
    await wait(t, 1500);
    await shot(t, '11b_viewer');
    await tap(t, 'Xuất hoặc chia sẻ');
    await shot(t, '11c_export');
    await tap(t, find.text(tr('Lưu vào máy')));
    await until(t, () => find.text(tr(Platform.isIOS ? 'Đã lưu vào thư viện ảnh' : 'Đã lưu vào album RetroReel')).evaluate().isNotEmpty, 'the saved copy', 40);
    await shot(t, '11d_saved');
    await home(t);

    step('sealed roll');
    for (final f in ['photo2.jpg', 'photo1.jpg']) {
      await lib.add('$box/$f', edit: const Edit(film: 'phuong'), sealed: true);
    }
    expect(lib.latent.length, 2);
    await shot(t, '11e_home_sealed');
    await tap(t, find.text(tr('Tráng cuộn')));
    await wait(t, 1500);
    await shot(t, '11f_developing');
    await until(t, () => lib.latent.length == 1, 'the first print', 40);
    await shot(t, '11g_developed');
    await tap(t, find.text(tr('Tấm tiếp theo')));
    await until(t, () => lib.latent.isEmpty, 'the last print', 40);
    await tap(t, find.text(tr('Đặt lên bàn soi')));
    await home(t);

    step('video editor');
    final clip = await lib.add('$box/clip.mp4', edit: const Edit(film: 'via-he'));
    expect(clip.seconds, closeTo(4, .15));
    await go(t, EditorRoom(clip.id));
    await wait(t, 2500);
    await shot(t, '12_video_film');
    await t.drag(find.bySemanticsLabel(tr('Cọ')).first, Offset(Words.rtl ? 320 : -320, 0));
    await wait(t);
    await tap(t, 'Thời gian');
    await shot(t, '13_video_time');
    await home(t);

    step('video export');
    // Untouched colour, played backwards: tool/e2e.sh decodes the result and checks every second.
    final watch = Stopwatch()..start();
    final plain = await lib.add('$box/clip.mp4');
    final back = plain.copy(clip: plain.clip!.copy(reverse: true));
    final out = await lib.export(back, side: 640);
    await out!.copy('$box/out_reverse.mp4');
    debugPrint('E2E-NOTE reverse export ${watch.elapsedMilliseconds} ms');
    final slow = plain.copy(clip: plain.clip!.pace(1, 2, .5).copy(smooth: true));
    await (await lib.export(slow, side: 640))!.copy('$box/out_slow.mp4');
    final again = await Codecs.I.probe('$box/out_slow.mp4');
    expect(again.seconds, closeTo(5, .2));
    expect(again.sound, isTrue);

    step('collage and montage');
    final media = [for (final p in lib.photos.where((p) => p.kind == Kind.photo).take(4)) p.media];
    await go(t, BoardRoom(board: Board.collage(media)));
    await shot(t, '14_collage');
    await home(t);
    final film = Board.slideshow([media[0], lib.byId(clip.id)!.media, media[1]]);
    await go(t, BoardRoom(board: film));
    await tap(t, 'Phát');
    await wait(t, 1800);
    await shot(t, '15_montage_playing');
    await home(t);
    final m = await lib.addBoard(film);
    await (await lib.export(m, side: 640))!.copy('$box/out_montage.mp4');
    final still = await lib.addBoard(Board.collage(media));
    await (await lib.export(still, side: 1600))!.copy('$box/out_collage.jpg');
    await (await lib.export(lib.byId(photo.id)!, side: 1600))!.copy('$box/out_photo.jpg');

    step('post');
    final nets = [...await Phone.networks('image/jpeg'), ...await Phone.networks('video/mp4')];
    debugPrint('E2E-NOTE networks ${[for (final n in nets) n.name]}');
    await tap(t, 'Đăng');
    await shot(t, '16_post_tab');
    final week = Prompt.weekOf(DateTime.now());
    await go(t, PublishRoom([lib.byId(photo.id)!, ?shotVideo], week: week));
    await t.enterText(find.byType(TextField).first, 'Tấm đầu tiên từ máy thật');
    await shot(t, '16b_typing');
    await tap(t, 'Thêm thẻ #retroreel');
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(t, 900);
    await shot(t, '17_publish');
    expect(await Phone.send('app.khong.co', ['$box/photo1.jpg'], 'image/jpeg', ''), isFalse);
    await home(t);
    lib.sent([photo.id, ?shotVideo?.id], week: week);
    await shot(t, '18_sent');
    await tap(t, 'Kệ phim');
    await shot(t, '19_shelf');
    await tap(t, find.text(tr('Nắng')).first);
    await tap(t, 'Lắp vào máy');
    await wait(t, 3000);
    expect(Film.byId(lib.prefs.film)!.family, Family.sun, reason: 'the camera takes the film on show');
    await shot(t, '19b_loaded');
    await home(t);
    await tap(t, 'Kệ phim');
    await go(t, FilmPage(Film.byId('via-he')!));
    await wait(t, 1500);
    await shot(t, '20_film_page');
    await home(t);
    debugPrint('E2E-NOTE place ${await Phone.where()}');
    await tap(t, 'Tôi');
    await shot(t, '21_me');
    for (var i = 0; i < 12 && find.text('Tiếng Việt').hitTestable().evaluate().isEmpty; i++) {
      await t.dragFrom(const Offset(200, 520), const Offset(0, -260));
      await wait(t, 500);
    }
    await tap(t, find.text('Tiếng Việt'));
    expect(find.text('Ngôn ngữ'), findsOneWidget);
    await shot(t, '21b_vietnamese');
    await tap(t, find.text('English'));
    expect(find.text('Language'), findsOneWidget);
    await tap(t, 'Bàn soi');
    await tap(t, 'Tạo mới');
    await shot(t, '22_create');
    debugPrint('E2E-DONE');
  }, timeout: const Timeout(Duration(minutes: 14)));
}
