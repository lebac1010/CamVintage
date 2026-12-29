import 'dart:math' as math;
import 'dart:ui';

import 'film.dart';

enum Tool {
  exposure('Phơi sáng', -1, 1),
  contrast('Tương phản', -1, 1),
  highlights('Vùng sáng', -1, 1),
  shadows('Vùng tối', -1, 1),
  temp('Nhiệt màu', -1, 1),
  tint('Sắc thái', -1, 1),
  saturation('Độ đậm', -1, 1),
  skin('Màu da', -1, 1),
  clarity('Độ trong', -1, 1),
  sharpen('Độ nét', 0, 1),
  fade('Phai', 0, 1),
  vignette('Tối góc', 0, 1),
  grain('Hạt', 0, 1),
  grainSize('Cỡ hạt', 0, 1),
  halation('Quầng sáng', 0, 1),
  shadowTint('Nhuộm tối', 0, 1),
  highlightTint('Nhuộm sáng', 0, 1),
  straighten('Cân thẳng', -1, 1),
  skewX('Nghiêng ngang', -1, 1),
  skewY('Nghiêng dọc', -1, 1);

  const Tool(this.label, this.min, this.max);
  final String label;
  final double min, max;
}

enum Fx {
  none('Không'),
  vhs('Băng VHS'),
  chroma('Lệch thấu kính'),
  glitch('Nhiễu sóng'),
  kaleido('Kính vạn hoa'),
  dual('Chụp chồng'),
  tri('Ba lần phơi'),
  reel8('Máy quay 8 mm'),
  scan('Quét lỗi');

  const Fx(this.label);
  final String label;
}

enum Leak {
  none('Không'),
  side('Hở lưng máy'),
  corner('Góc đỏ'),
  band('Vệt ngang'),
  prism('Lăng kính'),
  flare('Lóa ống kính');

  const Leak(this.label);
  final String label;
}

enum Frame {
  none('Không'),
  white('Lề giấy'),
  black('Lề đen'),
  instant('Ảnh lấy liền'),
  rebate('Mép phim 135'),
  gallery('Khung treo'),
  color('Viền màu'),
  super8('Phim 8 mm'),
  cine16('Phim 16 mm'),
  roll120('Phim 120'),
  torn('Mép xé');

  const Frame(this.label);
  final String label;
}

const tintColors = <Color>[
  Color(0xFFE53A2A), Color(0xFFF08A2C), Color(0xFFE9C83A), Color(0xFF4DAA57), Color(0xFF2C7BE0), Color(0xFF8E4BD0),
  Color(0xFFE86AA0), Color(0xFF1FB5AD),
];
const hslNames = ['Đỏ', 'Cam', 'Vàng', 'Lục', 'Lam', 'Tím'];

class Stroke {
  const Stroke(this.points, this.radius, this.burn);
  final List<Offset> points; // source uv
  final double radius; // fraction of source short side
  final bool burn;
  Map<String, Object?> toJson() =>
      {'p': [for (final o in points) ...[_r(o.dx), _r(o.dy)]], 'r': radius, 'b': burn};
  static Stroke from(Map j) {
    final p = (j['p'] as List).cast<num>();
    return Stroke([for (var i = 0; i + 1 < p.length; i += 2) Offset(p[i] + .0, p[i + 1] + .0)], (j['r'] as num) + .0, j['b'] == true);
  }
}

double _r(double v) => (v * 10000).roundToDouble() / 10000;

class Caption {
  const Caption(this.text, {this.pos = const Offset(.5, .5), this.size = .09, this.angle = 0, this.color = 0xFFF4EEE6, this.font = 0, this.align = 1, this.caps = false});
  static const limit = 256;
  final String text;
  final bool caps;
  String get shown => caps ? Film.big(text) : text;
  final Offset pos; // fraction of the picture
  final double size, angle;
  final int color, font, align;
  Caption copy({String? text, Offset? pos, double? size, double? angle, int? color, int? font, int? align, bool? caps}) => Caption(text ?? this.text,
      pos: pos ?? this.pos, size: size ?? this.size, angle: angle ?? this.angle, color: color ?? this.color, font: font ?? this.font, align: align ?? this.align, caps: caps ?? this.caps);
  Map<String, Object?> toJson() => {'t': text, 'x': pos.dx, 'y': pos.dy, 's': size, 'a': angle, 'c': color, 'f': font, 'l': align, if (caps) 'u': true};
  static Caption from(Map j) => Caption(j['t'] as String,
      pos: Offset((j['x'] as num) + .0, (j['y'] as num) + .0),
      size: (j['s'] as num) + .0,
      angle: (j['a'] as num) + .0,
      color: j['c'] as int,
      font: j['f'] as int,
      align: j['l'] as int, caps: j['u'] == true);
}

/// A full, immutable description of what was done to a photo. Originals are never touched.
class Edit {
  const Edit({
    this.film,
    this.strength = 1,
    this.character = 0,
    this.warmth = 0,
    this.values = const {},
    this.shadowHue = 4,
    this.highlightHue = 1,
    this.hsl = const {},
    this.crop = const Rect.fromLTWH(0, 0, 1, 1),
    this.turns = 0,
    this.flip = false,
    this.fx = Fx.none,
    this.fxAmount = .6,
    this.fxSeed = .3,
    this.leak = Leak.none,
    this.leakAmount = .8,
    this.leakSeed = .4,
    this.leakHue = 0,
    this.dust = 0,
    this.scratch = 0,
    this.burnEdge = 0,
    this.frame = Frame.none,
    this.frameColor = 0xFFE53A2A,
    this.stamp = false,
    this.captions = const [],
    this.strokes = const [],
    this.healed,
  });

  final String? film, healed;
  final double strength, character, warmth;
  final Map<Tool, double> values;
  final int shadowHue, highlightHue, turns, frameColor;

  /// Key is band * 3 + channel (hue, saturation, lightness).
  final Map<int, double> hsl;
  final Rect crop;
  final bool flip, stamp;
  final Fx fx;
  final Leak leak;
  final Frame frame;
  final double fxAmount, fxSeed, leakAmount, leakSeed, leakHue, dust, scratch, burnEdge;
  final List<Caption> captions;
  final List<Stroke> strokes;

  static const empty = Edit();
  static const _keep = Object();

  double v(Tool t) => values[t] ?? 0;
  Film? get stock => Film.byId(film);
  bool get isEmpty => toJson().isEmpty;

  Edit copy({
    Object? film = _keep, Object? healed = _keep, double? strength, double? character, double? warmth, Map<Tool, double>? values,
    int? shadowHue, int? highlightHue, Map<int, double>? hsl, Rect? crop, int? turns, bool? flip, Fx? fx, double? fxAmount, double? fxSeed,
    Leak? leak, double? leakAmount, double? leakSeed, double? leakHue, double? dust, double? scratch, double? burnEdge, Frame? frame, int? frameColor,
    bool? stamp, List<Caption>? captions, List<Stroke>? strokes,
  }) =>
      Edit(
        film: identical(film, _keep) ? this.film : film as String?,
        healed: identical(healed, _keep) ? this.healed : healed as String?,
        strength: strength ?? this.strength, character: character ?? this.character, warmth: warmth ?? this.warmth,
        values: values ?? this.values, shadowHue: shadowHue ?? this.shadowHue, highlightHue: highlightHue ?? this.highlightHue,
        hsl: hsl ?? this.hsl, crop: crop ?? this.crop, turns: turns ?? this.turns, flip: flip ?? this.flip, fx: fx ?? this.fx,
        fxAmount: fxAmount ?? this.fxAmount, fxSeed: fxSeed ?? this.fxSeed, leak: leak ?? this.leak, leakAmount: leakAmount ?? this.leakAmount,
        leakSeed: leakSeed ?? this.leakSeed, leakHue: leakHue ?? this.leakHue, dust: dust ?? this.dust, scratch: scratch ?? this.scratch,
        burnEdge: burnEdge ?? this.burnEdge, frame: frame ?? this.frame, frameColor: frameColor ?? this.frameColor, stamp: stamp ?? this.stamp, captions: captions ?? this.captions,
        strokes: strokes ?? this.strokes,
      );

  Edit set(Tool t, double x) {
    final m = Map.of(values);
    x.abs() < .004 ? m.remove(t) : m[t] = x.clamp(t.min, t.max);
    return copy(values: m);
  }

  Edit setHsl(int key, double x) {
    final m = Map.of(hsl);
    x.abs() < .004 ? m.remove(key) : m[key] = x.clamp(-1, 1);
    return copy(hsl: m);
  }

  /// What can travel to another photo: everything except geometry, brushwork, words and retouching.
  /// The untouched picture, still cut and set straight: what holding a finger on it compares with.
  Edit get unprinted => Edit(healed: healed, crop: crop, turns: turns, flip: flip, values: {for (final e in values.entries) if (e.key.index >= Tool.straighten.index) e.key: e.value});

  Edit get recipe => copy(
      crop: const Rect.fromLTWH(0, 0, 1, 1), turns: 0, flip: false, captions: const [], strokes: const [], healed: null,
      values: {for (final e in values.entries) if (e.key.index < Tool.straighten.index) e.key: e.value});

  /// Applies [r] while keeping this photo's own geometry, brushwork, words and retouching.
  Edit withRecipe(Edit r) => r.copy(
      crop: crop, turns: turns, flip: flip, captions: captions, strokes: strokes, healed: healed,
      values: {...r.recipe.values, for (final e in values.entries) if (e.key.index >= Tool.straighten.index) e.key: e.value});

  Map<String, Object?> toJson() {
    const d = empty;
    return {
      if (film != null) 'film': film,
      if (healed != null) 'healed': healed,
      if (strength != d.strength) 'str': strength,
      if (character != 0) 'chr': character,
      if (warmth != 0) 'wrm': warmth,
      if (values.isNotEmpty) 'val': {for (final t in Tool.values) t.name: ?values[t]},
      if (shadowHue != d.shadowHue) 'shh': shadowHue,
      if (highlightHue != d.highlightHue) 'hih': highlightHue,
      if (hsl.isNotEmpty) 'hsl': {for (final e in hsl.entries) '${e.key}': e.value},
      if (crop != d.crop) 'crop': [crop.left, crop.top, crop.width, crop.height],
      if (turns != 0) 'turn': turns,
      if (flip) 'flip': true,
      if (fx != Fx.none) ...{'fx': fx.name, 'fxa': fxAmount, 'fxs': fxSeed},
      if (leak != Leak.none) ...{'leak': leak.name, 'lka': leakAmount, 'lks': leakSeed, 'lkh': leakHue},
      if (dust != 0) 'dust': dust,
      if (scratch != 0) 'scr': scratch,
      if (burnEdge != 0) 'burn': burnEdge,
      if (frame != Frame.none) 'frame': frame.name,
      if (frame == Frame.color) 'frc': frameColor,
      if (stamp) 'stamp': true,
      if (captions.isNotEmpty) 'cap': [for (final c in captions) c.toJson()],
      if (strokes.isNotEmpty) 'brush': [for (final s in strokes) s.toJson()],
    };
  }

  static T _e<T extends Enum>(List<T> all, Object? n) => all.firstWhere((x) => x.name == n, orElse: () => all.first);

  static Edit from(Map j) {
    double n(String k, double d) => (j[k] as num?)?.toDouble() ?? d;
    final c = (j['crop'] as List?)?.cast<num>();
    final val = (j['val'] as Map?) ?? const {};
    return Edit(
      film: Film.byId(j['film'] as String?)?.id, healed: j['healed'] as String?,
      strength: n('str', 1), character: n('chr', 0), warmth: n('wrm', 0),
      values: {for (final t in Tool.values) if (val[t.name] is num) t: (val[t.name] as num).toDouble()},
      shadowHue: (j['shh'] as int?) ?? 4, highlightHue: (j['hih'] as int?) ?? 1,
      hsl: {for (final e in ((j['hsl'] as Map?) ?? const {}).entries) int.parse(e.key as String): (e.value as num).toDouble()},
      crop: c == null ? empty.crop : Rect.fromLTWH(c[0] + .0, c[1] + .0, c[2] + .0, c[3] + .0),
      turns: (j['turn'] as int?) ?? 0, flip: j['flip'] == true,
      fx: _e(Fx.values, j['fx']), fxAmount: n('fxa', .6), fxSeed: n('fxs', .3),
      leak: _e(Leak.values, j['leak']), leakAmount: n('lka', .8), leakSeed: n('lks', .4), leakHue: n('lkh', 0),
      dust: n('dust', 0), scratch: n('scr', 0), burnEdge: n('burn', 0), frame: _e(Frame.values, j['frame']), frameColor: (j['frc'] as int?) ?? 0xFFE53A2A, stamp: j['stamp'] == true,
      captions: [for (final x in (j['cap'] as List?) ?? const []) Caption.from(x as Map)],
      strokes: [for (final x in (j['brush'] as List?) ?? const []) Stroke.from(x as Map)],
    );
  }

  Size framed(Size src) => turns.isOdd ? src.flipped : src;

  /// Pixel size of the picture itself, before any border.
  Size content(Size src) {
    final f = framed(src);
    return Size(f.width * crop.width, f.height * crop.height);
  }

  /// Mirrors srcUv() in lab.frag, so a finger lands on the right source pixel.
  Offset toSource(Offset p, Size src) {
    final f = framed(src);
    final kx = v(Tool.skewX) * .7, ky = v(Tool.skewY) * .7;
    var x = crop.left + p.dx * crop.width - .5, y = crop.top + p.dy * crop.height - .5;
    final w = 1 + kx * x + ky * y, k = 1 - .5 * (kx.abs() + ky.abs());
    x = x / w * k;
    y = y / w * k;
    final a = v(Tool.straighten) * straightenMax, s = math.sin(a), c = math.cos(a);
    final z = c + s.abs() * math.max(f.width / f.height, f.height / f.width);
    final vx = x * f.width / z, vy = y * f.height / z;
    x = (c * vx + s * vy) / f.width;
    y = (-s * vx + c * vy) / f.height;
    if (flip) x = -x;
    final (u, t) = switch (turns % 4) { 1 => (y, -x), 2 => (-x, -y), 3 => (-y, x), _ => (x, y) };
    return Offset((u + .5).clamp(.001, .999), (t + .5).clamp(.001, .999));
  }

  /// A quarter turn clockwise of what is seen: the mirror and the leaning come after the turn, so they change with it.
  Edit turned() => copy(turns: (turns + (flip ? 3 : 1)) % 4, crop: Rect.fromLTWH(1 - crop.bottom, crop.left, crop.height, crop.width)).set(Tool.skewX, 0.0 - v(Tool.skewY)).set(Tool.skewY, v(Tool.skewX));

  /// What is seen, in a mirror.
  Edit mirrored() => copy(flip: !flip, crop: Rect.fromLTWH(1 - crop.right, crop.top, crop.width, crop.height)).set(Tool.straighten, 0.0 - v(Tool.straighten)).set(Tool.skewX, 0.0 - v(Tool.skewX));

  static const straightenMax = math.pi / 7.2; // 25 degrees
}

extension Undoing on Edit {
  Edit _lay((bool, int) way) {
    var e = way.$1 ? mirrored() : this;
    for (var i = 0; i < way.$2; i++) {
      e = e.turned();
    }
    return e;
  }

  /// The mirroring and quarter turns that lead from the way this lies to the way [to] does.
  (bool, int) _way(Edit to) {
    for (final m in const [false, true]) {
      for (var k = 0; k < 4; k++) {
        final e = _lay((m, k));
        if (e.flip == to.flip && e.turns % 4 == to.turns % 4) return (m, k);
      }
    }
    return (false, 0);
  }

  /// Takes back what one past step changed, leaving everything done since. [caption] is where the words that the step
  /// added stand by now, when they were changed after it.
  Edit without(Edit before, Edit after, {int caption = -1}) {
    if ((before.flip != after.flip || before.turns != after.turns) && '${before._lay(before._way(after)).toJson()}' == '${after.toJson()}') {
      // The step only turned or mirrored. What came later is laid over the picture as it was before.
      return _lay(_way(before._lay(after._way(this))));
    }
    final a = before.toJson(), b = after.toJson(), now = Map<String, Object?>.of(toJson());
    bool same(Object? x, Object? y) => '$x' == '$y';
    for (final k in {...a.keys, ...b.keys}) {
      if (same(a[k], b[k])) continue;
      if (k == 'val' || k == 'hsl') {
        final x = (a[k] as Map?) ?? const {}, y = (b[k] as Map?) ?? const {}, z = Map<String, Object?>.from((now[k] as Map?) ?? const {});
        for (final t in {...x.keys, ...y.keys}) {
          if (same(x[t], y[t]) || !same(z[t], y[t])) continue;
          x[t] == null ? z.remove(t) : z[t as String] = x[t];
        }
        now[k] = z;
      } else if (k == 'cap' || k == 'brush') {
        now[k] = _apart((a[k] as List?) ?? const [], (b[k] as List?) ?? const [], (now[k] as List?) ?? const [], k == 'cap' ? caption : -1);
      } else if (same(now[k], b[k])) { // Otherwise a later step decided about it.
        a[k] == null ? now.remove(k) : now[k] = a[k];
      }
    }
    return Edit.from(now);
  }

  /// [now] without what a step did that turned [a] into [b]; strokes and captions of other steps stay.
  static List<Object?> _apart(List<Object?> a, List<Object?> b, List<Object?> now, int since) {
    List<Object?> less(List<Object?> x, List<Object?> y) {
      final left = [for (final v in y) '$v'];
      return [for (final v in x) if (!left.remove('$v')) v];
    }

    final came = less(b, a), went = less(a, b), out = [...now];
    if (came.isEmpty) {
      // It only took away. Whatever has come back since stays single.
      final lack = [for (final v in less(a, now)) '$v'];
      return [for (final v in went) if (lack.remove('$v')) v, ...out];
    }
    for (final (i, c) in came.indexed) {
      var at = out.indexWhere((x) => '$x' == '$c');
      if (at < 0 && went.isEmpty) at = since;
      if (at < 0 || at >= out.length) continue;
      out.removeAt(at);
      if (i < went.length) out.insert(at, went[i]);
    }
    return out;
  }
}
