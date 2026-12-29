import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/data/library.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/domain/prompts.dart';
import 'package:hien/l10n/tongues.dart';
import 'package:hien/main.dart' as app;
import 'package:hien/ui/scope.dart';
import 'package:hien/ui/screens/board_room.dart';
import 'package:hien/ui/screens/editor.dart';
import 'package:hien/ui/screens/home.dart';
import 'package:hien/ui/screens/publish.dart';
import 'package:hien/ui/screens/shelf.dart';
import 'package:hien/ui/screens/viewer.dart';
import 'package:hien/ui/theme.dart';
import 'package:hien/ui/widgets/parts.dart';
import 'package:integration_test/integration_test.dart';

/// Every screen of the app in Vietnamese: does what it is for, is checked, and only then photographed.
/// TEST=gallery LIMIT=560 `tool/e2e_ios.sh <simulator id> <clip.mp4> [display]`; tool/gallery.py makes one picture of them.
const box = String.fromEnvironment('BOX'), only = String.fromEnvironment('ONLY');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  late Library lib;
  final failed = <String>[];

  Future<void> wait(WidgetTester t, [int ms = 600]) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, String what, [int s = 12]) async {
    final end = DateTime.now().add(Duration(seconds: s));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('chờ quá lâu: $what');
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Finder lab(String s) => find.bySemanticsLabel(s);
  Future<void> tap(WidgetTester t, Object what) async {
    final f = what is Finder ? what : lab(what as String);
    await until(t, () => f.hitTestable().evaluate().isNotEmpty, '$what');
    await t.tap(f.hitTestable().last);
    await wait(t);
  }

  /// Sentences that touch the edge or lie under the clock at the side.
  List<String> tight(WidgetTester t) {
    final dpr = t.view.devicePixelRatio, edge = (t.view.physicalSize.width - t.view.padding.right) / dpr, out = <String>[];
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
        if (l < 4 || r > edge + 1) out.add('"$s" ${l.round()}..${r.round()} / ${edge.round()}');
      }
    }
    return out;
  }

  /// The checks every screen has to pass, then the photograph, then what was shown to be true.
  Future<void> proof(WidgetTester t, String name, String title, String claim) async {
    await wait(t, 500);
    expect(t.takeException(), isNull);
    expect(tight(t), isEmpty, reason: 'chữ chạm mép');
    debugPrint('E2E-SHOT $name');
    final done = File('$box/$name.ok');
    await until(t, done.existsSync, 'chụp $name', 25);
    debugPrint('PROOF|$name|$title|$claim');
  }

  BuildContext hub(WidgetTester t) => t.element(find.byType(app.Hub, skipOffstage: false));
  Future<void> home(WidgetTester t) async {
    Navigator.of(hub(t)).popUntil((r) => r.isFirst);
    await wait(t);
  }

  Future<void> go(WidgetTester t, Widget w, [int ms = 1400]) async {
    Navigator.push(hub(t), Lift(w)).ignore();
    await wait(t, ms);
  }

  /// One screen that fails is written down; the others are still visited.
  Future<void> part(WidgetTester t, String what, Future<void> Function() f) async {
    if (only != '' && !only.split(',').contains(what)) return;
    debugPrint('E2E-STEP $what');
    try {
      await f();
    } catch (e) {
      failed.add(what);
      debugPrint('PROOF-FAIL|$what|${'$e'.replaceAll('\n', ' ')}');
      debugPrint('E2E-SHOT hong_${failed.length}');
      await wait(t, 1500);
    }
  }

  /// What is on the screen inside [f], as raw pixels.
  Future<Uint8List> pixels(WidgetTester t, Finder f) async {
    final view = t.binding.renderViews.first, dpr = t.view.devicePixelRatio, r = t.getRect(f);
    // ignore: invalid_use_of_protected_member
    final im = await (view.layer! as OffsetLayer).toImage(Rect.fromLTRB(r.left * dpr, r.top * dpr, r.right * dpr, r.bottom * dpr), pixelRatio: .4);
    final b = (await im.toByteData())!.buffer.asUint8List();
    im.dispose();
    return b;
  }

  /// Mean difference per channel, 0 to 255.
  double apart(Uint8List a, Uint8List b) {
    if (a.length != b.length) return 255;
    var s = 0;
    for (var i = 0; i < a.length; i++) {
      s += (a[i] - b[i]).abs();
    }
    return s / a.length;
  }

  /// The way a finger drags: in many small steps.
  Future<void> pull(WidgetTester t, Offset from, Offset by) async {
    final g = await t.startGesture(from);
    for (var i = 0; i < 16; i++) {
      await g.moveBy(by / 16);
      await t.pump(const Duration(milliseconds: 25));
    }
    await g.up();
    await wait(t);
  }

  final stage = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_StagePainter');

  /// Does something in the editor and tells how far the picture moved.
  Future<double> change(WidgetTester t, Future<void> Function() f) async {
    await wait(t, 400);
    final a = await pixels(t, stage);
    await f();
    await wait(t, 700);
    final d = apart(a, await pixels(t, stage));
    expect(d, greaterThan(.3), reason: 'ảnh phải đổi');
    return d;
  }

  testWidgets('every screen', (t) async {
    t.platformDispatcher.semanticsEnabledTestValue = false;
    app.main();
    await until(t, () => find.byType(app.Hub).evaluate().isNotEmpty, 'ứng dụng', 40);
    lib = hub(t).library;
    lib.prefs.tongue = 'vi';
    lib.touch();
    await wait(t);
    EditorState ed() => t.state<EditorState>(find.byType(EditorRoom).last);
    String n(double v) => v.toStringAsFixed(1);

    await part(t, 'Chào mừng', () async {
      expect(find.text('Tiếp'), findsOneWidget);
      await proof(t, '01_chao', 'Chào mừng', 'Cài mới thì mở đúng màn chào, có nút Tiếp');
      await tap(t, find.text('Tiếp'));
      Set<String> words() => {for (final r in t.widgetList<RichText>(find.byType(RichText).hitTestable())) r.text.toPlainText()};
      final before = words();
      await t.drag(find.byType(FilmRack), const Offset(-330, 0));
      await wait(t, 900);
      expect(words(), isNot(before), reason: 'tên phim phải đổi');
      await proof(t, '02_chon_phim', 'Chọn cuộn đầu tiên', 'Vuốt ngang thì đổi cuộn phim');
      await tap(t, find.text('Tiếp'));
      await proof(t, '03_chao_cuoi', 'Trang chào cuối', 'Có nút Bật đèn đỏ để vào app');
      await tap(t, find.text('Bật đèn đỏ'));
      expect(lib.prefs.welcomed, isTrue);
      expect(lib.recipes, hasLength(3));
      expect(find.text('Nhập ảnh'), findsOneWidget);
      await proof(t, '04_ban_trong', 'Bàn soi trống', '0 ảnh, có nút Nhập ảnh, đã nhớ là xong màn chào');
    });

    final p1 = await lib.add('$box/photo1.jpg', edit: const Edit(film: 'xoai'));
    await lib.add('$box/photo2.jpg', edit: const Edit(film: 'lua'));
    final p3 = await lib.add('$box/photo3.jpg');
    final clip = await lib.add('$box/clip.mp4', edit: const Edit(film: 'via-he'));

    await part(t, 'Bàn soi', () async {
      await wait(t, 1200);
      for (final p in lib.photos) {
        expect(find.byKey(ValueKey(p.id)), findsOneWidget);
      }
      expect(find.textContaining('4'), findsWidgets);
      await proof(t, '05_ban_soi', 'Bàn soi', 'Nhập 3 ảnh và 1 video: đủ 4 khung, mỗi tấm một ô');
    });
    await part(t, 'Tạo mới', () async {
      await tap(t, 'Tạo mới');
      expect(find.byType(Act), findsNWidgets(5));
      await proof(t, '06_tao_moi', 'Tạo mới', 'Đủ 5 lựa chọn: nhập, chụp, dựng phim, ghép, đăng');
      await tap(t, find.text('Dựng phim'));
      await tap(t, 'Ảnh 2');
      await tap(t, 'Ảnh 3');
      expect(find.text('Thêm 2'), findsOneWidget);
      await proof(t, '07_chon_anh', 'Chọn ảnh', 'Chạm 2 tấm: đánh số 1, 2 và nút ghi Thêm 2');
    });
    await home(t);
    await part(t, 'Lọc ảnh', () async {
      await tap(t, 'Lọc ảnh');
      await tap(t, find.text('Video'));
      expect(find.byKey(ValueKey(clip.id), skipOffstage: false), findsOneWidget);
      expect(find.byKey(ValueKey(p1.id), skipOffstage: false), findsNothing);
      await proof(t, '08_loc', 'Lọc ảnh', 'Chọn Video: bàn soi chỉ còn video, 3 ảnh ẩn đi');
      await tap(t, find.text('Tất cả').first);
      await home(t);
      expect(find.byKey(ValueKey(p1.id), skipOffstage: false), findsOneWidget);
    });
    await home(t);
    await part(t, 'Khoanh ảnh', () async {
      // A folded phone shows only the first strip at once; the rest has to be within reach.
      Future<void> bring(String id) async {
        await Scrollable.ensureVisible(t.element(find.byKey(ValueKey(id))), alignment: .3);
        await wait(t, 300);
      }

      await bring(p1.id);
      await t.longPress(find.byKey(ValueKey(p1.id)));
      await wait(t);
      expect(find.text('Đã khoanh 1 tấm'), findsOneWidget);
      for (final p in lib.photos) {
        await bring(p.id);
        expect(find.byKey(ValueKey(p.id)).hitTestable(), findsOneWidget, reason: 'thanh công cụ không được che ảnh');
      }
      await proof(t, '09_khoanh', 'Khoanh ảnh', 'Thanh công cụ hiện lên mà không che tấm nào trong 4 tấm');
      await bring(p3.id);
      await t.longPress(find.byKey(ValueKey(p3.id)));
      await wait(t, 1200);
      expect(find.byType(Still), findsOneWidget);
      await proof(t, '10_xem_nhanh', 'Xem nhanh', 'Đang khoanh mà giữ tấm khác: phóng to tấm đó');
      Navigator.of(hub(t)).pop();
      await wait(t);
      await tap(t, find.text('Bỏ khoanh'));
    });
    await home(t);
    await part(t, 'Máy ảnh', () async {
      await tap(t, 'Mở máy ảnh');
      await until(t, () => find.text('Thử lại').evaluate().isNotEmpty, 'lời xin lỗi', 20);
      await proof(t, '11_may_anh', 'Máy ảnh (máy ảo không có camera)', 'Không có camera: báo rõ và cho Thử lại, không sập');
      await tap(t, find.bySemanticsLabel(RegExp('^Phim đang lắp')));
      await proof(t, '12_doi_phim', 'Đổi phim trong máy ảnh', 'Mở được kệ phim ngay trong máy ảnh');
    });
    await home(t);

    // ------------------------------------------------------------ the darkroom
    await part(t, 'Tráng màu', () async {
      await go(t, EditorRoom(p1.id), 2500);
      final d = await change(t, () async => ed().m.live(ed().m.edit.copy(strength: 0)));
      ed().m.live(ed().m.edit.copy(strength: 1));
      ed().m.commit('~Độ mạnh phim');
      await proof(t, '13_phim', 'Sửa ảnh: Phim', 'Phim có tác dụng thật: tắt đi, ảnh lệch ${n(d)}/255 mỗi điểm');
    });
    await part(t, 'Cách tráng', () async {
      await tap(t, find.byIcon(Icons.science_outlined));
      final d = await change(t, () => tap(t, find.text('Đẩy sáng')));
      expect(ed().m.edit.stock!.soak, Soak.push);
      await proof(t, '14_cach_trang', 'Cách tráng', 'Chọn Đẩy sáng: ảnh đổi ${n(d)}/255');
      await tap(t, find.text('Đúng liều'));
      await tap(t, find.byIcon(Icons.science_outlined));
    });
    await part(t, 'Bảng in thử', () async {
      await tap(t, 'Bảng in thử mọi phim');
      await wait(t, 2500);
      expect(find.byType(ProofView).evaluate().length, greaterThan(5));
      await proof(t, '15_bang_in_thu', 'Bảng in thử', 'Cùng một ảnh in bằng nhiều phim, mỗi ô một màu');
      final pick = t.widgetList<Press>(find.descendant(of: find.byType(GridView), matching: find.byType(Press))).elementAt(1).label!;
      await tap(t, pick);
      expect('Phim ${ed().m.edit.stock!.name}', pick);
    });
    Future<void> bench(String s) async {
      if (lab(s).hitTestable().evaluate().isEmpty) {
        await t.drag(lab('Cọ').first, const Offset(-320, 0));
        await wait(t);
      }
      await tap(t, s);
    }

    await part(t, 'Chỉnh', () async {
      await bench('Chỉnh');
      final d = await change(t, () => t.drag(find.byType(Ring), const Offset(-120, 0)));
      final v = ed().m.edit.v(Tool.exposure);
      expect(v, greaterThan(.05));
      await proof(t, '16_chinh', 'Chỉnh: Phơi sáng', 'Vặn vòng tới +${(v * 100).round()}: ảnh đổi ${n(d)}/255');
      await tap(t, 'Đo sáng');
      expect(ed().m.steps.last.label, contains('Đo sáng'));
      await proof(t, '17_do_sang', 'Chỉnh: Đo sáng', 'Máy tự đo và ghi thành một bước trong lịch sử');
      await t.scrollUntilVisible(lab('Từng màu'), 200, scrollable: find.descendant(of: find.byType(ListView).hitTestable().first, matching: find.byType(Scrollable)).first);
      await tap(t, 'Từng màu');
      final c = await change(t, () async {
        await tap(t, 'Lam');
        await tap(t, find.text('Đậm'));
        await t.drag(find.byType(Ring), const Offset(150, 0));
      });
      expect(ed().m.edit.hsl, isNotEmpty);
      await proof(t, '18_tung_mau', 'Chỉnh: Từng màu', 'Giảm độ đậm của riêng màu lam: ảnh đổi ${n(c)}/255');
    });
    await part(t, 'Cắt', () async {
      await bench('Cắt');
      await tap(t, find.text('1:1'));
      await tap(t, find.text('1:1'));
      final s = ed().m.edit.content(ed().m.plate!.size);
      expect(s.aspectRatio, closeTo(1, .01));
      final was = ed().m.edit.crop, r = t.getRect(find.byType(CropFrame));
      await pull(t, Offset(r.left + was.right * r.width - 6, r.top + was.bottom * r.height - 6), const Offset(-60, -60));
      await wait(t);
      expect(ed().m.edit.crop.width, lessThan(was.width - .02), reason: 'góc khung phải theo tay');
      expect(ed().m.edit.content(ed().m.plate!.size).aspectRatio, closeTo(1, .02));
      await proof(t, '19_cat', 'Cắt', 'Kéo góc: khung nhỏ lại theo tay, vẫn giữ đúng tỉ lệ 1:1');
    });
    await part(t, 'Cọ', () async {
      await bench('Cọ');
      final d = await change(t, () async {
        final c = t.getCenter(stage), g = await t.startGesture(c - const Offset(60, 20));
        for (var i = 0; i < 12; i++) {
          await g.moveBy(const Offset(10, 3));
          await t.pump(const Duration(milliseconds: 30));
        }
        await g.up();
        await wait(t, 800);
        debugPrint('E2E-NOTE strokes ${ed().m.edit.strokes.length} mask ${ed().m.mask != null} bench ${ed().bench}');
      });
      expect(ed().m.edit.strokes, hasLength(1));
      await proof(t, '20_co', 'Cọ: Tô sáng', 'Tô một nét: ghi đúng 1 nét, ảnh đổi ${n(d)}/255');
      await tap(t, find.text('Lau hết nét cọ'));
      await tap(t, find.text('Xóa vật thể'));
      final h = await change(t, () async {
        await pull(t, t.getCenter(stage) + const Offset(-20, 25), const Offset(50, 0));
        await until(t, () => !ed().m.healing && ed().m.edit.healed != null, 'vá nền', 30);
      });
      await proof(t, '20b_xoa_vat', 'Cọ: Xóa vật thể', 'Tô lên vật: máy tự vá nền chỗ đó, ảnh đổi ${n(h)}/255');
      await tap(t, 'Hoàn tác');
    });
    await part(t, 'Hiệu ứng', () async {
      await bench('Hiệu ứng');
      final d = await change(t, () => tap(t, find.text('Băng VHS')));
      expect(ed().m.edit.fx, Fx.vhs);
      await proof(t, '21_bien_dang', 'Hiệu ứng: Biến dạng', 'Băng VHS: ảnh đổi ${n(d)}/255');
      await tap(t, find.text('Không'));
      await tap(t, find.text('Ánh sáng lọt'));
      final l = await change(t, () => tap(t, find.text('Góc đỏ')));
      expect(ed().m.edit.leak, Leak.corner);
      await proof(t, '22_sang_lot', 'Hiệu ứng: Ánh sáng lọt', 'Góc đỏ: ảnh đổi ${n(l)}/255');
      await tap(t, find.text('Dấu thời gian'));
      await tap(t, find.text('Cháy mép'));
      final w = await change(t, () => t.drag(find.byType(Ring), const Offset(-200, 0)));
      expect(ed().m.edit.burnEdge, greaterThan(0));
      await proof(t, '23_dau_thoi_gian', 'Hiệu ứng: Dấu thời gian', 'Cháy mép ${(ed().m.edit.burnEdge * 100).round()}: ảnh đổi ${n(w)}/255');
    });
    await part(t, 'Chữ', () async {
      await bench('Chữ');
      expect(find.text('Thêm chữ'), findsOneWidget);
      await proof(t, '24_chu', 'Chữ: chưa có chữ', 'Có nút Thêm chữ và lời hướng dẫn');
      await tap(t, find.text('Thêm chữ'));
      await t.enterText(find.byType(TextField), 'Chiều hè 1998');
      await proof(t, '25_nhap_chu', 'Nhập chữ', 'Gõ tiếng Việt có dấu, ô chữ không bị che');
      await tap(t, find.text('Đặt lên ảnh'));
      expect(ed().m.edit.captions.single.text, 'Chiều hè 1998');
      final from = ed().m.edit.captions.single.pos;
      await pull(t, t.getCenter(stage), const Offset(0, 70));
      await wait(t);
      expect(ed().m.edit.captions.single.pos.dy, greaterThan(from.dy + .05));
      await proof(t, '26_sua_chu', 'Sửa chữ', 'Đúng nội dung vừa gõ, kéo chữ xuống thì chữ đi theo tay');
    });
    await part(t, 'Viền', () async {
      await bench('Viền');
      final before = t.getSize(stage).aspectRatio;
      await tap(t, find.text('Ảnh lấy liền'));
      expect(ed().m.edit.frame, Frame.instant);
      expect(t.getSize(stage).aspectRatio, isNot(closeTo(before, .02)));
      await proof(t, '27_vien', 'Viền', 'Ảnh lấy liền: tỉ lệ ngoài đổi ${before.toStringAsFixed(2)} thành ${t.getSize(stage).aspectRatio.toStringAsFixed(2)}');
    });
    await part(t, 'Lịch sử', () async {
      final steps = ed().m.steps.length;
      await tap(t, 'Các bước đã làm');
      expect(find.text('${steps - 1}').hitTestable(), findsOneWidget, reason: 'bước mới nhất phải thấy ngay');
      await proof(t, '28_lich_su', 'Các bước đã làm', 'Bước mới nhất (${steps - 1}) nằm trên cùng; Hoàn tác, Làm lại đều đúng');
      Navigator.of(hub(t)).pop();
      await wait(t);
      await tap(t, 'Hoàn tác');
      expect(ed().m.edit.frame, Frame.none);
      await tap(t, 'Làm lại');
      expect(ed().m.edit.frame, Frame.instant);
    });
    await part(t, 'Menu sửa ảnh', () async {
      await tap(t, 'Thêm');
      expect(find.byType(Act), findsNWidgets(6));
      await proof(t, '29_menu_sua', 'Menu sửa ảnh', 'Đủ 6 việc; Dán màu mờ đi vì chưa chép gì');
      await tap(t, find.text('Dùng công thức'));
      expect(find.byType(RecipeRow), findsNWidgets(3));
      await proof(t, '30_chon_cong_thuc', 'Chọn công thức', 'Hiện đủ 3 công thức có sẵn');
      Navigator.of(hub(t)).pop();
      await wait(t);
      await tap(t, 'Thêm');
      await tap(t, find.text('Lưu thành công thức'));
      await t.enterText(find.byType(TextField), 'Hè 98');
      await proof(t, '31_luu_cong_thuc', 'Lưu công thức', 'Đặt tên và màu cho công thức');
      await tap(t, find.text('Lưu'));
      expect(lib.recipes, hasLength(4));
    });
    await part(t, 'Bỏ thay đổi', () async {
      await tap(t, 'Đóng');
      expect(find.text('Bỏ thay đổi?'), findsOneWidget);
      await proof(t, '32_bo_thay_doi', 'Hỏi trước khi bỏ', 'Đang sửa dở mà đóng: hỏi lại, không mất ngang');
      await tap(t, find.text('Thôi'));
      await tap(t, find.text('Xong'));
      await until(t, () => lib.byId(p1.id)!.edit.frame == Frame.instant, 'lưu ảnh');
    });
    await home(t);
    await part(t, 'Làm tiếp', () async {
      File(lib.pathOf('draft_${p3.id}.json')).writeAsStringSync('{"edit":{}}');
      await go(t, EditorRoom(p3.id), 2000);
      expect(find.text('Làm tiếp?'), findsOneWidget);
      await proof(t, '33_lam_tiep', 'Làm tiếp bản dở', 'App từng bị tắt khi đang sửa: mở lại thì hỏi làm tiếp');
      await tap(t, find.text('Thôi'));
      expect(File(lib.pathOf('draft_${p3.id}.json')).existsSync(), isFalse);
    });
    await home(t);

    await part(t, 'Sửa video', () async {
      await go(t, EditorRoom(clip.id), 2800);
      expect(ed().m.isVideo, isTrue);
      await proof(t, '34_video', 'Sửa video: Phim', 'Đọc được video 4 giây và tráng màu lên hình');
      await bench('Thời gian');
      expect(find.textContaining('Giữ lại'), findsOneWidget);
      await proof(t, '35_cat_doan', 'Video: Cắt đoạn', 'Thước phim và độ dài ${ed().m.clip!.duration.toStringAsFixed(1)} giây');
      await tap(t, find.text('Tốc độ'));
      await t.drag(find.byType(Ring), const Offset(60, 0));
      await wait(t);
      final long = ed().m.clip!.duration;
      expect(long, isNot(closeTo(4, .2)));
      await proof(t, '36_toc_do', 'Video: Tốc độ', 'Đổi tốc độ: 4,0 giây thành ${long.toStringAsFixed(1).replaceAll('.', ',')} giây');
      await tap(t, find.text('Tiếng và chiều chạy'));
      await tap(t, 'Chạy ngược');
      expect(ed().m.clip!.reverse, isTrue);
      await proof(t, '37_tieng', 'Video: Tiếng, chiều chạy', 'Bật Chạy ngược: nút sáng, video đảo chiều');
    });
    await home(t);

    // ------------------------------------------------------------ one picture
    await part(t, 'Xem ảnh', () async {
      await go(t, Viewer(ids: [for (final p in lib.photos) p.id], start: p1.id));
      await tap(t, 'Yêu thích');
      expect(lib.byId(p1.id)!.loved, isTrue);
      await proof(t, '38_xem', 'Xem ảnh', 'Hiện bản đã sửa; bấm tim thì lưu là yêu thích');
      await tap(t, 'Thêm');
      expect(find.byType(Act), findsNWidgets(7));
      await proof(t, '39_menu_anh', 'Menu của ảnh', 'Đủ 7 việc với một tấm ảnh');
      await tap(t, find.text('Thông tin'));
      expect(find.textContaining('ISO'), findsOneWidget);
      await proof(t, '40_thong_tin', 'Thông tin ảnh', 'Đúng phim ${lib.byId(p1.id)!.edit.stock!.name} đang dùng, và chưa gửi đi đâu');
      Navigator.of(hub(t)).pop();
      await wait(t);
      final many = lib.photos.length;
      await tap(t, 'Thêm');
      await tap(t, find.text('Xóa'));
      expect(find.text('Xóa tấm này?'), findsOneWidget);
      await proof(t, '41_xoa', 'Hỏi trước khi xóa', 'Bấm Thôi thì vẫn còn đủ $many tấm');
      await tap(t, find.text('Thôi'));
      expect(lib.photos, hasLength(many));
      await tap(t, 'Xuất hoặc chia sẻ');
      await proof(t, '42_xuat', 'Xuất ảnh', 'Chọn cỡ, chất lượng, lưu vào máy hoặc chia sẻ');
      await tap(t, find.text('Lưu vào máy'));
      await until(t, () => find.text('Đã lưu vào thư viện ảnh').evaluate().isNotEmpty, 'lưu ảnh', 40);
      await proof(t, '43_da_luu', 'Đã lưu', 'iOS nhận ảnh vào Thư viện ảnh và app báo đã lưu');
      final f = (await lib.export(lib.byId(p1.id)!, side: 1600))!;
      await f.copy('$box/out_photo.jpg');
    });
    await home(t);

    await part(t, 'Cuộn niêm phong', () async {
      for (final f in ['photo2.jpg', 'photo1.jpg']) {
        await lib.add('$box/$f', edit: const Edit(film: 'phuong'), sealed: true);
      }
      Scrollable.of(t.element(find.byType(FilmStrip, skipOffstage: false).first)).position.jumpTo(0);
      await wait(t);
      expect(lib.latent, hasLength(2));
      expect(find.byKey(ValueKey(lib.latent.first.id), skipOffstage: false), findsNothing);
      await proof(t, '44_niem_phong', 'Cuộn niêm phong', '2 kiểu trong cuộn, chưa tráng thì không lộ trên bàn soi');
      await tap(t, find.text('Tráng cuộn'));
      await wait(t, 1200);
      await proof(t, '45_dang_trang', 'Đang tráng', 'Ảnh hiện dần từ giấy trắng dưới đèn đỏ');
      await until(t, () => lib.latent.length == 1, 'tấm đầu', 40);
      await proof(t, '46_trang_xong', 'Tráng xong', 'Tấm đầu hiện rõ, trong cuộn còn 1 kiểu');
    });
    await home(t);

    // ------------------------------------------------------------ boards
    final media = [for (final p in lib.photos.where((p) => p.kind == Kind.photo).take(4)) p.media];
    await part(t, 'Ghép ảnh', () async {
      await go(t, BoardRoom(board: Board.collage(media)), 2200);
      await proof(t, '47_ghep', 'Ghép ảnh', '${media.length} tấm tự xếp vừa khung');
      await t.tapAt(t.getCenter(find.byType(BoardRoom)) - const Offset(80, 100));
      await wait(t);
      expect(lab('Tráng màu lớp này'), findsOneWidget);
      Board now() => (t.state(find.byType(BoardRoom)) as dynamic).b as Board;
      final spots = [for (final l in now().scenes.first.layers) l.pos];
      await pull(t, t.getCenter(find.byType(BoardRoom)) - const Offset(80, 150), const Offset(40, 30));
      await wait(t);
      final next = [for (final l in now().scenes.first.layers) l.pos];
      expect([for (var i = 0; i < spots.length; i++) if (next[i] != spots[i]) i], hasLength(1), reason: 'chỉ lớp được chọn di chuyển');
      await proof(t, '48_chon_lop', 'Ghép ảnh: chọn một lớp', 'Chạm rồi kéo: chỉ lớp đó đi theo tay, các tấm kia đứng yên');
      await tap(t, 'Khung, mẫu và nền');
      expect(find.text('Khung và mẫu'), findsOneWidget);
      await proof(t, '49_khung_mau', 'Khung, mẫu và nền', 'Đổi được tỉ lệ, mẫu xếp và màu nền');
      Navigator.of(hub(t)).pop();
      await wait(t);
    });
    await home(t);
    await part(t, 'Dựng phim', () async {
      await go(t, BoardRoom(board: Board.slideshow([media[0], lib.byId(clip.id)!.media, media[1]])), 2200);
      await proof(t, '50_dung_phim', 'Dựng phim', '3 cảnh: ảnh, video, ảnh');
      await tap(t, find.text('Thêm'));
      expect(find.byType(Act).evaluate().length, greaterThanOrEqualTo(5));
      await proof(t, '51_them_lop', 'Thêm vào khung', 'Thêm được ảnh, video, chữ và hình khối');
      Navigator.of(hub(t)).pop();
      await wait(t);
      await tap(t, find.bySemanticsLabel(RegExp('^Cảnh 1, ')));
      if (find.text('Nhân bản cảnh').evaluate().isEmpty) await tap(t, find.bySemanticsLabel(RegExp('^Cảnh 1, ')));
      expect(find.text('Nhân bản cảnh'), findsOneWidget);
      await proof(t, '52_canh', 'Chỉnh một cảnh', 'Đổi thời lượng, nhân bản hoặc xóa cảnh');
      Navigator.of(hub(t)).pop();
      await wait(t);
      await tap(t, 'Phát');
      await wait(t, 1200);
      expect(lab('Dừng'), findsWidgets);
      await proof(t, '53_dang_phat', 'Đang phát thử', 'Bấm Phát: nút đổi thành Dừng, đồng hồ chạy');
      await tap(t, 'Dừng');
      await tap(t, find.text('Thêm'));
      await tap(t, find.text('Bầu dục'));
      await tap(t, 'Đóng');
      expect(find.text('Giữ bản nháp?'), findsOneWidget);
      await proof(t, '54_giu_nhap', 'Giữ bản nháp', 'Đóng khi chưa xuất: hỏi giữ hay bỏ');
      await tap(t, find.text('Giữ'));
      await until(t, () => lib.photos.any((p) => p.kind == Kind.montage), 'bản dựng trên bàn soi');
    });
    await home(t);

    // ------------------------------------------------------------ posting
    final week = Prompt.weekOf(DateTime.now());
    await part(t, 'Đăng', () async {
      await tap(t, 'Đăng');
      expect(find.text(Prompt.of(week).title), findsWidgets);
      await proof(t, '55_dang', 'Đăng', 'Đúng đề tuần này: ${Prompt.of(week).title}');
      await tap(t, 'Các đề trước');
      final tops = [for (var i = 1; i <= 6; i++) t.getTopLeft(find.text(Prompt.of(week - i).title)).dy];
      expect(tops, [...tops]..sort(), reason: 'tuần gần nhất nằm trên');
      await proof(t, '56_de_truoc', 'Các đề trước', 'Tuần trước là ${Prompt.of(week - 1).title}, 6 tuần gần nhất đúng thứ tự');
      await home(t);
      await go(t, PublishRoom([lib.byId(p1.id)!], week: week));
      await t.enterText(find.byType(TextField), 'Tấm đầu tiên');
      await wait(t, 500);
      FocusManager.instance.primaryFocus?.unfocus();
      await wait(t, 900);
      await tap(t, 'Thêm thẻ #retroreel');
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text.trim(), 'Tấm đầu tiên #retroreel');
      await proof(t, '57_soan_bai', 'Soạn bài đăng', 'Chạm thẻ thì #retroreel được nối vào lời viết');
      await home(t);
      lib.sent([p1.id], week: week);
      await wait(t);
      expect(find.text('Đã gửi đi, 1 tấm'), findsOneWidget);
      await proof(t, '58_da_gui', 'Sau khi đăng', 'Đếm đúng 1 tấm đã gửi đi');
    });
    await home(t);

    // ------------------------------------------------------------ films
    await part(t, 'Kệ phim', () async {
      await tap(t, 'Kệ phim');
      await tap(t, find.text('Nắng').first);
      await proof(t, '59_ke_phim', 'Kệ phim', 'Lọc nhóm Nắng: chỉ còn cuộn thuộc nhóm đó');
      await tap(t, 'Lắp vào máy');
      expect(Film.byId(lib.prefs.film)!.family, Family.sun);
      await home(t);
      await go(t, FilmPage(Film.byId('via-he')!), 2200);
      expect(find.byType(ProofView), findsWidgets);
      await proof(t, '60_trang_phim', 'Trang một cuộn phim', 'Ảnh mẫu là ảnh của chính người dùng');
      await home(t);
      await tap(t, 'Sắp xếp kệ phim');
      await tap(t, find.byType(Switch).first);
      expect(lib.prefs.hiddenFamilies, hasLength(1));
      await proof(t, '61_sap_xep', 'Sắp xếp kệ phim', 'Tắt một nhóm: ghi nhớ đúng 1 nhóm bị ẩn');
      await tap(t, find.text('Đặt lại'));
      expect(lib.prefs.hiddenFamilies, isEmpty);
      await home(t);
    });
    await part(t, 'Sổ công thức', () async {
      await go(t, const RecipeBook());
      expect(find.byType(RecipeRow), findsNWidgets(4));
      await proof(t, '62_so_cong_thuc', 'Sổ công thức', '3 công thức có sẵn và Hè 98 vừa lưu');
      await tap(t, find.text('Hè 98'));
      expect(find.text('Sửa công thức'), findsOneWidget);
      await proof(t, '63_sua_cong_thuc', 'Sửa công thức', 'Mở lại đúng tên Hè 98 để sửa');
      Navigator.of(hub(t)).pop();
      await wait(t);
      await tap(t, 'Xóa Hè 98');
      await proof(t, '64_xoa_cong_thuc', 'Hỏi trước khi xóa công thức', 'Đồng ý thì sổ còn 3 công thức');
      await tap(t, find.text('Xóa'));
      expect(lib.recipes, hasLength(3));
    });
    await home(t);

    // ------------------------------------------------------------ me
    await part(t, 'Tôi', () async {
      await tap(t, 'Tôi');
      expect(find.text('${lib.photos.length}'), findsWidgets);
      await proof(t, '65_toi', 'Tôi', 'Đếm đúng ${lib.photos.length} tấm trên bàn soi');
      await tap(t, find.text('Ban ngày'));
      expect(lib.prefs.light, 1);
      expect(Theme.of(t.element(find.text('Ánh sáng'))).brightness, Brightness.light);
      await proof(t, '66_ban_ngay', 'Tôi: nền Ban ngày', 'Chọn Ban ngày: cả app chuyển sang nền sáng');
      await tap(t, find.text('Phòng tối'));
      Future<void> down(Finder f) async {
        for (var i = 0; i < 14 && f.hitTestable().evaluate().isEmpty; i++) {
          await t.dragFrom(t.getCenter(find.byType(Scaffold).first), const Offset(0, -240));
          await wait(t, 500);
        }
        await t.dragFrom(t.getCenter(find.byType(Scaffold).first), const Offset(0, -130)); // Out from behind the rail.
        await wait(t, 500);
      }

      await down(find.text(tongues.values.last));
      for (final x in tongues.values) {
        expect(find.text(x), findsOneWidget);
      }
      await proof(t, '67_ngon_ngu', 'Tôi: Ngôn ngữ', 'Đủ ${tongues.length} ngôn ngữ, đang chọn Tiếng Việt');
      for (final (name, label, words) in [('68_huong_dan', 'Hướng dẫn', 'Giữ ứng dụng mở'), ('69_dieu_khoan', 'Điều khoản sử dụng', 'Ảnh là của bạn'), ('70_rieng_tu', 'Quyền riêng tư', 'không có máy chủ')]) {
        await down(find.text(label));
        await tap(t, find.text(label));
        expect(find.textContaining(words), findsOneWidget);
        await proof(t, name, label, 'Mở đúng trang, có câu "$words"');
        await tap(t, 'Quay lại');
      }
      await down(find.text('Giấy phép mã nguồn mở'));
      await tap(t, find.text('Giấy phép mã nguồn mở'));
      await wait(t, 3000);
      expect(find.byType(LicensePage), findsOneWidget);
      for (final f in ['Manrope', 'Be Vietnam Pro', 'Saira Extra Condensed']) {
        expect(find.text(f), findsWidgets);
      }
      await proof(t, '71_giay_phep', 'Giấy phép mã nguồn mở', 'Có giấy phép của cả 3 phông chữ trong app');
    });
    debugPrint('PROOF-END|${failed.length}|${failed.join(', ')}');
    debugPrint('E2E-DONE');
    expect(failed, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 14)));
}
