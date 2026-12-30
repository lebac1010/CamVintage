import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../../data/library.dart';
import '../../data/phone.dart';
import '../../domain/film.dart';
import '../scope.dart';
import '../rate.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'export.dart';
import 'shelf.dart';
import '../../l10n/tongues.dart';
import '../words.dart';

/// What the person has made so far, kept only on this phone.
class _Tally extends StatelessWidget {
  const _Tally(this.lib);
  final Library lib;
  @override
  Widget build(BuildContext context) {
    final films = <String, int>{};
    for (final p in lib.photos) {
      if (p.edit.stock?.base case final f?) films[f] = (films[f] ?? 0) + 1;
    }
    final top = films.entries.isEmpty ? null : Film.byId(films.entries.reduce((a, b) => b.value > a.value ? b : a).key);
    Widget cell(String n, String t) => Expanded(child: Padding(padding: const EdgeInsetsDirectional.only(end: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(n, style: T.display.copyWith(fontSize: 34)), Snug(t, style: T.label.copyWith(color: context.soft))])));
    return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 0),
        child: Column(children: [
          Row(children: [
            cell('${lib.photos.length}', 'tấm trên bàn soi'),
            cell('${films.length}', 'cuộn đã dùng'),
            cell('${lib.photos.where((p) => p.posted).length}', 'đã gửi đi'),
          ]),
          if (top != null)
            Press(
                label: 'Phim hay dùng nhất: ${top.name}',
                onTap: () => Navigator.push(context, Lift(FilmPage(top))),
                child: SizedBox(
                    height: 150,
                    child: Row(children: [
                      SizedBox(width: 150, child: Canister(top, yaw: -.25, pull: .5)),
                      const SizedBox(width: 14),
                      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Hay dùng nhất', style: T.label.copyWith(color: context.soft)), Text(top.name, style: T.title)])),
                    ]))),
        ]));
  }
}

class _Version extends StatefulWidget {
  const _Version();
  @override
  State<_Version> createState() => _VersionState();
}

class _VersionState extends State<_Version> {
  late final _name = Phone.version();
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: _name,
      builder: (_, s) => s.data == null
          ? const SizedBox()
          : Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 20, 0), child: Text('Phiên bản ${s.data}', style: T.label.copyWith(color: context.soft, fontWeight: FontWeight.w400))));
}

/// The fourth tab: a small tally, then every switch.
class Settings extends StatelessWidget {
  const Settings({super.key});

  @override
  Widget build(BuildContext context) {
    final lib = context.library, p = lib.prefs;
    Widget head(String t) => Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 26, 20, 4), child: Text(t, style: T.title));
    Widget flip(String t, bool v, void Function(bool) set, [String? note]) => SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        title: Text(t, style: T.strong.copyWith(fontWeight: FontWeight.w500)),
        subtitle: note == null ? null : Text(note, style: T.label.copyWith(color: context.soft, fontWeight: FontWeight.w400)),
        value: v,
        onChanged: (x) {
          set(x);
          lib.touch();
        });
    return Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(bottom: false, child: ListenableBuilder(
            listenable: lib,
            builder: (context, _) => ListView(padding: const EdgeInsets.only(bottom: 140), children: [
                  const Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 16, 20, 0), child: Text('Tôi', style: T.display)),
                  _Tally(lib),
                  head('Ánh sáng'),
                  Chips<int>(items: const [0, 1, 2], value: p.light, padding: const EdgeInsets.symmetric(horizontal: 20), label: (i) => const ['Phòng tối', 'Ban ngày', 'Theo máy'][i], onTap: (i) {
                    p.light = i;
                    lib.touch();
                  }),
                  flip('Bớt chuyển động', p.calm, (v) => p.calm = v, 'Tắt nước gợn, hiệu ứng nghiêng và cảnh chuyển màn.'),
                  flip('Rung khi vặn vòng chỉnh', p.haptics, (v) => p.haptics = Feel.on = v),
                  head('Máy ảnh'),
                  flip('Mở máy ảnh khi vào ứng dụng', p.cameraFirst, (v) => p.cameraFirst = v),
                  flip('Chạm đâu cũng chụp', p.bigShutter, (v) => p.bigShutter = v, 'Cả khung ngắm thành nút chụp. Nhấn giữ để lấy nét.'),
                  flip('Lấy nét theo khuôn mặt', p.faces, (v) => p.faces = v, 'Nét và sáng bám theo người gần nhất khi chụp ảnh. Không nhận diện ai, không lưu gì.'),
                  flip('Cuộn niêm phong', p.sealed, (v) => p.sealed = v, 'Ảnh chụp chỉ hiện ra sau khi tráng. Mỗi cuộn ${Library.rollLength} kiểu.'),
                  flip('Ghi vị trí khi chụp', p.geotag, (v) {
                    p.geotag = v;
                    // Asks for the permission now, not in the middle of a shot.
                    if (v) {
                      Phone.mayLocate().then((may) {
                        if (may) return;
                        p.geotag = false;
                        lib.touch();
                        if (context.mounted) say(context, 'RetroReel chưa được phép biết vị trí. Bật quyền trong Cài đặt của máy rồi thử lại.');
                      });
                    }
                  }, 'Chỉ lưu trong máy.'),
                  flip('Kèm vị trí khi xuất ảnh', p.sharePlace, (v) => p.sharePlace = v, 'Đổi được ở từng lần xuất. Khi đăng lên mạng xã hội, vị trí luôn được bỏ đi.'),
                  Act(Icons.save_alt_rounded, 'Xuất tất cả ảnh', lib.photos.isEmpty ? null : () => exportSheet(context, lib.photos), note: '${lib.photos.length} tấm trên bàn soi'),
                  head('Ngôn ngữ'),
                  Chips<String>(
                      spread: true,
                      items: [...tongues.keys, 'phone'],
                      value: p.tongue,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      label: (t) => tongues[t] ?? 'Theo máy',
                      onTap: (t) {
                        p.tongue = t;
                        lib.touch();
                      }),
                  head('Về RetroReel'),
                  Act(Icons.help_outline_rounded, 'Hướng dẫn', () => _read(context, 'Hướng dẫn', '$_help\n\n$_slow ${Platform.isIOS ? _stay : _behind}')),
                  Act(Icons.star_outline_rounded, 'Đánh giá ứng dụng', () => rateApp(context)),
                  Act(Icons.rate_review_outlined, 'Viết góp ý', () => writeOpinion(context)),
                  Act(Icons.gavel_rounded, 'Điều khoản sử dụng', () => _read(context, 'Điều khoản sử dụng', _terms)),
                  ListenableBuilder(
                      listenable: context.growth,
                      builder: (context, _) => context.growth.privacyOptionsRequired
                          ? Act(Icons.tune_rounded, 'Quyền riêng tư quảng cáo', () => context.growth.showPrivacyOptionsForm())
                          : const SizedBox.shrink()),
                  Act(Icons.shield_outlined, 'Quyền riêng tư', () => _read(context, 'Quyền riêng tư', '$_privacy\n\n$contact\n$privacyPage')),
                  Act(Icons.article_outlined, 'Giấy phép mã nguồn mở', () => showLicensePage(context: context, applicationName: 'RetroReel')),
                  const _Version(),
                ]))));
  }

  static void _read(BuildContext c, String t, String body) => Navigator.push(
      c,
      Lift(Scaffold(
          appBar: Bar(t),
          // Long reading has room for letters as large as the phone asks for.
          body: Sides(Builder(builder: (c) => SingleChildScrollView(padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 60), child: Text(body, textScaler: MediaQueryData.fromView(View.of(c)).textScaler, style: T.body.copyWith(fontSize: 16, height: 1.65))))))));
}

const _help = '''Chụp: chạm nút đỏ ở giữa, hoặc kéo mạnh bàn soi xuống. Chạm vào cảnh để lấy nét, kéo vòng mặt trời để đo sáng ở chỗ khác. Chạm cuộn phim cạnh nút chụp để đổi phim và cách tráng. Nút bù sáng mở thêm ISO và tốc độ, nếu máy cho chỉnh tay.

Cuộn niêm phong: bật ổ khóa trong máy ảnh. Ảnh nằm trong cuộn cho tới khi bạn tráng, lắc nhẹ máy để ảnh hiện nhanh hơn.

Tráng màu: mở một tấm rồi chọn Tráng màu. Vuốt ngang để đổi phim, kéo cuộn phim lên để màu đậm hơn. Nút bình thí nghiệm đổi cách tráng của cuộn đó. Nhấn giữ ảnh để xem bản gốc. Nút đồng hồ mở lại mọi bước đã làm, bỏ riêng từng bước cũng được.

Chép màu sang tấm khác: nhấn giữ một tấm trên bàn soi, chọn Chép màu, khoanh những tấm khác rồi Dán màu. Màu hay dùng thì lưu thành công thức.

Dựng phim và ghép ảnh: khoanh vài tấm rồi chọn Dựng phim hoặc Ghép ảnh. Chạm hai lần vào một lớp để tráng màu riêng lớp đó.

Mang ảnh từ nơi khác vào: bấm dấu cộng trên bàn soi, hoặc chọn Chia sẻ trong ứng dụng khác rồi chọn RetroReel. Giữ biểu tượng RetroReel ngoài màn hình chính để mở thẳng máy ảnh.

Xem nhanh: khi đang khoanh ảnh, nhấn giữ một tấm khác.

Đăng: mở tab Đăng, chọn ảnh, viết vài lời rồi chạm vào ứng dụng muốn đăng. Instagram và Facebook không nhận lời kèm ảnh, nên RetroReel chép sẵn lời để bạn dán vào.''';
const _slow = 'Video xuất lâu là do máy phải tráng từng khung hình.', _behind = 'Trên Android, bạn cứ dùng ứng dụng khác trong lúc chờ.', _stay = 'Giữ ứng dụng mở cho tới khi xong.';

const _terms = '''Ảnh là của bạn. RetroReel không nhận quyền gì trên ảnh, dù bạn chụp, nhập hay đăng.

Khi bạn mang ảnh sang ứng dụng khác, điều khoản của ứng dụng đó được áp dụng.

Ứng dụng được cung cấp như hiện có. Ảnh nằm trong thư mục riêng của ứng dụng và mất khi gỡ ứng dụng, nên hãy xuất những tấm quan trọng vào máy.''';

const _privacy = '''RetroReel không có tài khoản. Ảnh, video và mọi chỉnh sửa nằm trong thư mục riêng của ứng dụng trên máy bạn và không bao giờ được tải lên máy chủ.

Đo sáng, tìm khuôn mặt để lấy nét, gợi ý phim và xóa vật thể đều chạy hoàn toàn trên máy và không lưu lại gì về khuôn mặt.

RetroReel sử dụng Google AdMob để hiển thị quảng cáo và Firebase Analytics để đo lường mức độ sử dụng ẩn danh (như lượt mở màn hình, chụp, chỉnh sửa, xuất ảnh) nhằm cải thiện ứng dụng. Các dịch vụ của Google có thể thu thập dữ liệu chẩn đoán và mã định danh thiết bị theo chính sách quyền riêng tư của Google. Bạn có thể điều chỉnh lựa chọn quyền riêng tư quảng cáo ngay trong mục Cài đặt khi áp dụng.

Vị trí chỉ được ghi khi bạn bật trong Cài đặt, và chỉ rời khỏi máy khi bạn chọn kèm vị trí lúc xuất ảnh. Khi đăng lên mạng xã hội, vị trí luôn được bỏ đi.

Khi bạn chọn một mạng xã hội, RetroReel giao ảnh đã in cho ứng dụng đó trên máy. Từ lúc ấy, ảnh do ứng dụng đó xử lý.''';
