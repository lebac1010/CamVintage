import 'dart:math' as math;
import 'dart:ui';

enum Family {
  street('Phố'),
  sun('Nắng'),
  face('Chân dung'),
  night('Đêm'),
  mono('Đen trắng'),
  past('Ngày xưa'),
  odd('Lạ');

  const Family(this.label);
  final String label;
}

/// How a roll is developed. Every stock takes every bath, so the shelf holds films × baths looks.
enum Soak {
  normal('Đúng liều', 'Như nhà sản xuất dặn.'),
  push('Đẩy sáng', 'Tráng lâu hơn: gắt, hạt to, bắt sáng khỏe.'),
  pull('Kéo sáng', 'Tráng ngắn hơn: êm, nhạt, giữ vùng sáng.'),
  silver('Giữ bạc', 'Bỏ bước tẩy bạc: nặng, lì, ít màu.'),
  cross('Tráng chéo', 'Thuốc của loại phim khác: màu lệch hẳn.'),
  stale('Quá hạn', 'Phim để quên trong ngăn kéo: mờ, ngả tím.');

  const Soak(this.label, this.note);
  final String label, note;
}

/// One hand-mixed film stock. The numbers are the emulsion: there is no LUT file.
class Film {
  const Film(
    this.id,
    this.given,
    this.iso,
    this.family,
    this.note,
    this.a,
    this.b, {
    this.sat = 1,
    this.con = .15,
    this.lift = const [0, 0, 0],
    this.gam = const [1, 1, 1],
    this.gain = const [1, 1, 1],
    this.sh = const [0, 0, 0],
    this.hi = const [0, 0, 0],
    this.grain = .1,
    this.hal = 0,
    this.cross = 0,
    this.mix,
    this.soak = Soak.normal,
  });

  final String id, given, note;

  /// What the box says, in the language the app speaks.
  String get name => say(given);
  static String Function(String) say = (s) => s;

  /// Capitals, the way the language of the app writes them.
  static String Function(String) big = (s) => s.toUpperCase();
  final int iso;
  final Family family;
  final Color a, b;
  final double sat, con, grain, hal, cross;
  final List<double> lift, gam, gain, sh, hi;

  /// Channel weights for black and white stocks.
  final List<double>? mix;
  bool get isMono => mix != null;
  final Soak soak;

  /// The stock itself, whatever it is developed in.
  String get base => baseOf(id);
  static String baseOf(String id) => id.split('+').first;
  String get title => soak == Soak.normal ? name : '$name, ${say(soak.label.toLowerCase())}';

  /// The same stock in another bath.
  Film dip(Soak s) => byId(s == Soak.normal ? base : '$base+${s.name}')!;

  Film _dip(Soak s) {
    List<double> add(List<double> v, List<double> d) => [for (var i = 0; i < 3; i++) v[i] + d[i]];
    List<double> mul(List<double> v, List<double> d) => [for (var i = 0; i < 3; i++) v[i] * d[i]];
    Film make({double? sat, double? con, double? grain, double? hal, List<double>? lift, List<double>? gam, List<double>? gain, List<double>? sh, List<double>? hi, int? iso}) =>
        Film('$id+${s.name}', given, iso ?? this.iso, family, s.note, a, b,
            sat: sat ?? this.sat, con: con ?? this.con, grain: grain ?? this.grain, hal: hal ?? this.hal, cross: cross, mix: mix, soak: s,
            lift: lift ?? this.lift, gam: gam ?? this.gam, gain: gain ?? this.gain, sh: sh ?? this.sh, hi: hi ?? this.hi);
    return switch (s) {
      Soak.normal => this,
      Soak.push => make(iso: iso * 4, con: con + .2, sat: sat * 1.08, grain: grain * 1.8 + .06, hal: hal + .12, gam: mul(gam, const [.94, .94, .95])),
      Soak.pull => make(iso: math.max(12, iso ~/ 2), con: con - .16, sat: sat * .84, grain: grain * .6, lift: add(lift, const [.035, .035, .035]), gam: mul(gam, const [.9, .9, .9])),
      Soak.silver => make(con: con + .24, sat: sat * .42, grain: grain + .12, gam: mul(gam, const [1.04, 1.04, 1.04])),
      Soak.cross => make(con: con + .16, sat: sat * 1.18, gain: mul(gain, const [1, 1, .86]), sh: add(sh, const [-.035, .015, .06]), hi: add(hi, const [.03, .045, -.08])),
      Soak.stale => make(con: con - .12, sat: sat * .76, grain: grain + .16, hal: hal + .1, lift: add(lift, const [.07, .035, .065]), gain: mul(gain, const [.98, .94, .9])),
    };
  }

  List<double> get matrix {
    if (mix != null) return [...mix!, ...mix!, ...mix!];
    final d = 1 - 2 * cross;
    return [d, cross, cross, cross, d, cross, cross, cross, d];
  }

  static Film? byId(String? id) => id == null ? null : _index[id];
  static final Map<String, Film> _index = {
    for (final f in films)
      for (final s in Soak.values)
        if (f._dip(s) case final d) d.id: d,
  };
}

const films = <Film>[
  // Phố
  Film('via-he', 'Vỉa Hè', 400, Family.street, 'Xanh rêu trong bóng, da ấm vừa đủ.', Color(0xFF1F4D3A), Color(0xFFF2D9A0),
      sat: .92, con: .24, lift: [.02, .035, .03], gam: [1, .97, 1.03], sh: [-.02, .015, .005], hi: [.025, .01, -.03], grain: .16, hal: .12),
  Film('hang-ma', 'Hàng Mã', 200, Family.street, 'Đỏ giấy, vàng nhũ, tương phản gắt.', Color(0xFFD3241C), Color(0xFFFFC83A),
      sat: 1.22, con: .34, gam: [.93, 1, 1.05], gain: [1, .97, .92], hi: [.03, .01, -.03], grain: .1),
  Film('cot-den', 'Cột Đèn', 800, Family.street, 'Phố chạng vạng, lam ngả lục.', Color(0xFF153B4A), Color(0xFFFF8A4C),
      sat: .95, con: .28, lift: [.01, .03, .045], gam: [1.05, .98, .95], sh: [-.03, .01, .035], hi: [.045, .015, -.025], grain: .24, hal: .3),
  Film('gach-bong', 'Gạch Bông', 160, Family.street, 'Màu men dịu, trung tính sạch.', Color(0xFF2E7F86), Color(0xFFF4EBDD),
      sat: .98, con: .12, lift: [.02, .02, .02], hi: [.01, .008, 0], grain: .07),
  Film('mua-rao', 'Mưa Rào', 400, Family.street, 'Xám bạc, lam nhẹ, mặt đường bóng.', Color(0xFF50616B), Color(0xFFD9E3E6),
      sat: .68, con: .3, lift: [.015, .022, .035], gam: [1.03, 1, .96], sh: [-.012, 0, .02], grain: .18),
  Film('xich-lo', 'Xích Lô', 100, Family.street, 'Nâu gỗ, đỏ sẫm, chậm rãi.', Color(0xFF6B2F1E), Color(0xFFE8B98A),
      sat: .88, con: .2, lift: [.035, .02, .012], gam: [.95, 1, 1.07], hi: [.03, .012, -.02], grain: .13),
  // Nắng
  Film('muoi', 'Muối', 50, Family.sun, 'Biển trưa, trắng cháy, xanh trong.', Color(0xFFE9F3F2), Color(0xFF1287A5),
      sat: 1.05, con: .1, lift: [.03, .035, .04], gam: [.9, .88, .87], hi: [.01, .015, .01], grain: .05, hal: .1),
  Film('xoai', 'Xoài Chín', 200, Family.sun, 'Vàng mật, bóng đổ ấm.', Color(0xFFFFB01F), Color(0xFF3B6B2A),
      sat: 1.12, con: .16, lift: [.03, .018, 0], gam: [.92, .96, 1.1], hi: [.04, .022, -.05], grain: .1, hal: .18),
  Film('ruong-bac-thang', 'Bậc Thang', 100, Family.sun, 'Lục non nhiều lớp, trời nhạt.', Color(0xFF7FB53C), Color(0xFFF5F1C9),
      sat: 1.1, con: .18, gam: [1.02, .93, 1.04], hi: [.02, .025, -.02], grain: .07),
  Film('phuong', 'Phượng', 160, Family.sun, 'Đỏ hè, da sáng, trời cyan.', Color(0xFFEF3B2D), Color(0xFF7FD3DE),
      sat: 1.15, con: .15, lift: [.02, .02, .035], gam: [.94, .98, .96], sh: [0, .01, .025], grain: .08),
  Film('cat', 'Cát Lún', 64, Family.sun, 'Be khô, bạc màu dưới nắng.', Color(0xFFD9BE94), Color(0xFF7C5B3B),
      sat: .74, con: .08, lift: [.05, .04, .028], gam: [.93, .96, 1.02], hi: [.02, .01, -.015], grain: .09),
  Film('sen', 'Đầm Sen', 100, Family.sun, 'Hồng phấn trên nền lục nước.', Color(0xFFF08FA8), Color(0xFF2C6B55),
      sat: 1.04, con: .12, lift: [.025, .03, .03], gam: [.95, .97, .98], sh: [-.015, .015, .008], hi: [.025, 0, .012], grain: .07),
  // Chân dung
  Film('lua', 'Lụa', 160, Family.face, 'Da mịn, chuyển sáng rất êm.', Color(0xFFF1D8C9), Color(0xFFB2574A),
      sat: .92, con: .04, lift: [.025, .02, .022], gam: [.92, .95, .97], hi: [.018, .008, 0], grain: .05, cross: .02),
  Film('ma-hong', 'Má Hồng', 200, Family.face, 'Hồng khỏe, nền dịu.', Color(0xFFE98A7F), Color(0xFFFFF1E6),
      sat: 1, con: .1, lift: [.03, .02, .025], gam: [.92, .97, .97], hi: [.022, .004, .008], grain: .06),
  Film('nha', 'Nhà', 400, Family.face, 'Đèn vàng trong bếp, gần gũi.', Color(0xFFC8762B), Color(0xFFFFE3B3),
      sat: .95, con: .14, lift: [.03, .02, .01], gam: [.93, .97, 1.08], hi: [.03, .014, -.03], grain: .14, hal: .2),
  Film('gio-mua', 'Gió Mùa', 100, Family.face, 'Lạnh, trong, da vẫn sống.', Color(0xFF8FAFC4), Color(0xFFF3EDE8),
      sat: .84, con: .16, lift: [.015, .022, .035], gam: [.98, .97, .92], sh: [-.012, 0, .02], hi: [.012, 0, .004], grain: .08),
  Film('ao-dai', 'Áo Dài', 125, Family.face, 'Trắng ngà, tương phản cổ điển.', Color(0xFFFAF3E3), Color(0xFF26324A),
      sat: .88, con: .22, lift: [.012, .012, .02], gam: [.95, .96, 1], hi: [.018, .012, -.008], grain: .07),
  Film('tan-nhang', 'Tàn Nhang', 320, Family.face, 'Chi tiết rõ, màu thật thà.', Color(0xFFA85B36), Color(0xFFDDE4D2),
      sat: .96, con: .26, gam: [.98, 1, 1.02], grain: .15),
  // Đêm
  Film('neon', 'Bảng Hiệu', 800, Family.night, 'Neon loang, đen sâu.', Color(0xFFFF2D6B), Color(0xFF19E0D2),
      sat: 1.2, con: .3, lift: [.02, .01, .05], gam: [.97, 1.04, .92], sh: [.012, -.015, .04], hi: [.015, 0, .012], grain: .24, hal: .62),
  Film('sodium', 'Đèn Cao Áp', 1600, Family.night, 'Cam natri của những năm cũ.', Color(0xFFFF7A1A), Color(0xFF20130C),
      sat: .82, con: .24, lift: [.035, .015, .005], gam: [.88, 1, 1.22], hi: [.055, .012, -.06], grain: .34, hal: .5),
  Film('cho-dem', 'Chợ Đêm', 800, Family.night, 'Đỏ lam đối nhau, ồn ào.', Color(0xFF3B2B8C), Color(0xFFFF6A3D),
      sat: 1.14, con: .22, lift: [.02, .015, .055], gam: [.95, 1.02, .93], sh: [0, -.012, .045], hi: [.05, .012, -.03], grain: .26, hal: .4),
  Film('trang', 'Trăng Suông', 400, Family.night, 'Lam bạc gần như đơn sắc.', Color(0xFF26406E), Color(0xFFDCE6F2),
      sat: .5, con: .2, lift: [.012, .025, .06], gam: [1.08, 1, .88], sh: [-.02, 0, .035], grain: .2, hal: .15),
  Film('karaoke', 'Karaoke', 1600, Family.night, 'Tím hồng, rực và hơi say.', Color(0xFFB02BE0), Color(0xFFFFB3E6),
      sat: 1.18, con: .18, lift: [.05, .01, .07], gam: [.92, 1.1, .9], sh: [.03, -.03, .05], hi: [.02, -.012, .03], grain: .3, hal: .45),
  // Đen trắng
  Film('muc-tau', 'Mực Tàu', 100, Family.mono, 'Đen đặc, trắng giấy dó.', Color(0xFF0E0E0E), Color(0xFFF2EDE2),
      con: .55, grain: .12, mix: [.34, .5, .16]),
  Film('than', 'Than', 400, Family.mono, 'Hạt thô, bóng dày.', Color(0xFF2B2B2B), Color(0xFFB9B9B9),
      con: .4, lift: [.02, .02, .02], grain: .42, mix: [.4, .4, .2]),
  Film('khoi', 'Khói', 200, Family.mono, 'Xám dài, đen nhạt.', Color(0xFF8B8B88), Color(0xFFEDEDE8),
      con: -.05, lift: [.09, .09, .09], gam: [.92, .92, .92], grain: .16, mix: [.3, .55, .15]),
  Film('troi-do', 'Trời Đỏ', 125, Family.mono, 'Kính lọc đỏ, mây nổi khối.', Color(0xFF7E1414), Color(0xFFEFEFEF),
      con: .5, gam: [1.06, 1.06, 1.06], grain: .14, mix: [.86, .2, -.06]),
  Film('ngoc-trai', 'Ngọc Trai', 50, Family.mono, 'Mịn, ngả bạc lạnh.', Color(0xFFC9CDD1), Color(0xFF2A2E33),
      con: .16, lift: [.02, .022, .028], hi: [-.004, 0, .01], grain: .04, mix: [.3, .5, .2]),
  Film('anh-the', 'Ảnh Thẻ', 100, Family.mono, 'Nâu sepia tiệm ảnh.', Color(0xFF7A5A3A), Color(0xFFF0E2C8),
      con: .18, lift: [.06, .04, .02], gain: [1, .95, .84], gam: [.95, 1, 1.06], grain: .14, mix: [.4, .45, .15]),
  // Ngày xưa
  Film('bao-cap', 'Tem Phiếu', 100, Family.past, 'Phai, ngả lục, đen bạc.', Color(0xFF7B8A5C), Color(0xFFE9DDB9),
      sat: .62, con: .06, lift: [.085, .09, .065], gain: [.96, .96, .86], gam: [.98, .95, 1.03], grain: .2, cross: .04),
  Film('album-ba', 'Album Bà', 64, Family.past, 'Vàng ố ở mép ký ức.', Color(0xFFC79A4B), Color(0xFF5B3A1E),
      sat: .7, con: .02, lift: [.1, .072, .045], gain: [1, .94, .8], gam: [.92, .97, 1.06], grain: .18, cross: .05),
  Film('hoi-cho', 'Hội Chợ 88', 200, Family.past, 'Màu in rẻ tiền mà vui.', Color(0xFFE84A8A), Color(0xFF2FB6B0),
      sat: 1.16, con: .12, lift: [.055, .035, .07], gam: [.93, 1.02, .97], sh: [.012, -.012, .03], hi: [.025, .02, -.035], grain: .17),
  Film('bang-tu', 'Băng Từ', 400, Family.past, 'Lem đỏ, xanh lạnh kiểu video.', Color(0xFF1B1B1F), Color(0xFF6E7BFF),
      sat: 1.05, con: .05, lift: [.05, .05, .08], gam: [.97, .96, .92], sh: [.01, -.008, .03], grain: .24, hal: .22, cross: .05),
  Film('ccd', 'Máy Cỏ 2004', 80, Family.past, 'Cảm biến nhỏ, flash gắt, trời lơ.', Color(0xFFB8C2CC), Color(0xFF0067C8),
      sat: 1.18, con: .36, gam: [.96, .95, .9], gain: [.99, 1, 1], sh: [-.008, 0, .02], grain: .12),
  Film('chieu-bong', 'Bãi Chiếu Bóng', 500, Family.past, 'Cam lam điện ảnh, da nổi.', Color(0xFF0E5461), Color(0xFFF08B3E),
      sat: .98, con: .3, lift: [.008, .022, .032], gam: [.98, 1, .99], sh: [-.035, .01, .03], hi: [.045, .012, -.04], grain: .15, hal: .3),
  // Lạ
  Film('rua-cheo', 'Rửa Chéo', 100, Family.odd, 'Thuốc sai loại, màu nổi loạn.', Color(0xFFC6E000), Color(0xFF14357A),
      sat: 1.3, con: .42, lift: [0, .02, .1], gain: [1, 1, .82], gam: [1.05, .9, 1.1], sh: [-.03, .02, .03], hi: [.02, .04, -.07], grain: .18),
  Film('hong-ngoai', 'Hồng Ngoại', 400, Family.odd, 'Lá thành hồng, trời thành mực.', Color(0xFFFF5FA2), Color(0xFF10243C),
      sat: 1.18, con: .26, gam: [.82, 1.1, .98], sh: [.01, -.03, .03], hi: [.05, -.03, .02], grain: .2, hal: .35, cross: .12),
  Film('ran-pho-mai', 'Tráng Bạc', 200, Family.odd, 'Bỏ tẩy bạc: gắt, nhạt, nặng.', Color(0xFF9AA0A3), Color(0xFF1A1C1D),
      sat: .38, con: .52, grain: .28),
  Film('qua-han', 'Quá Hạn 1997', 200, Family.odd, 'Ngả tím, lệch, không đoán được.', Color(0xFF7D4E8E), Color(0xFFE3C77A),
      sat: .82, con: -.02, lift: [.1, .05, .1], gain: [.98, .92, .88], gam: [.95, 1.06, .97], hi: [.02, .03, -.03], grain: .38, hal: .2, cross: .04),
  Film('nuoc-mam', 'Hổ Phách', 80, Family.odd, 'Một màu hổ phách từ trong ra.', Color(0xFFB5520B), Color(0xFFFFD27A),
      con: .3, lift: [.06, .015, 0], gain: [1, .82, .48], gam: [.82, 1.05, 1.4], grain: .16, hal: .25, mix: [.45, .45, .1]),
];
