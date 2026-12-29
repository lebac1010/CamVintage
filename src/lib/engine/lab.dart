import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import '../domain/edit.dart';
import '../domain/film.dart';

/// Writes uniforms in declaration order.
class Uniforms {
  Uniforms(this.shader);
  final ui.FragmentShader shader;
  int _i = 0;
  void f(double v) => shader.setFloat(_i++, v);
  void all(Iterable<double> v) => v.forEach(f);
  void color(Color c) => all([c.r, c.g, c.b]);
  void film(Film? film, {double strength = 1, double character = 0, double warmth = 0}) {
    if (film == null) {
      all([0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0]);
      return;
    }
    all([strength, character, warmth, film.isMono ? 1 : 0]);
    all(film.matrix);
    all(film.lift);
    all(film.gam);
    all(film.gain);
    all(film.sh);
    all(film.hi);
    all([film.con, film.sat, film.grain, film.hal]);
  }
}

/// A decoded photo plus the small blurred copy that local tone tools need.
class Plate {
  Plate(this.image, this.blur);
  final ui.Image image, blur;
  Size get size => Size(image.width + .0, image.height + .0);
  void dispose() {
    image.dispose();
    blur.dispose();
  }
}

class Lab {
  Lab._(this._lab, this.live, this.canister, this.develop, this.tray, this._black);
  final ui.FragmentProgram _lab, live, canister, develop, tray;
  final ui.Image _black;
  static late final Lab I;
  static bool ready = false;

  static Future<void> load() async {
    if (ready) return;
    final p = await Future.wait(['lab', 'live', 'canister', 'develop', 'tray'].map((n) => ui.FragmentProgram.fromAsset('shaders/$n.frag')));
    I = Lab._(p[0], p[1], p[2], p[3], p[4], await _draw(2, 2, (c) => c.drawColor(const Color(0xFF000000), BlendMode.src)));
    ready = true;
  }

  static Future<ui.Image> _draw(int w, int h, void Function(Canvas) paint) async {
    final r = ui.PictureRecorder();
    paint(Canvas(r));
    final p = r.endRecording();
    try {
      return await p.toImage(w, h);
    } finally {
      p.dispose();
    }
  }

  /// Decodes with the long side capped, so a 50 MP photo never lands in memory whole.
  Future<Plate> open(String path, {int longSide = 2048}) async => fromBytes(await File(path).readAsBytes(), longSide: longSide);

  Future<Plate> fromBytes(Uint8List bytes, {int longSide = 2048}) async => fromImage(await picture(bytes, longSide: longSide));

  Future<ui.Image> picture(Uint8List bytes, {int longSide = 2048}) async {
    final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(buf, getTargetSize: (w, h) {
      final m = math.max(w, h);
      return m <= longSide ? ui.TargetImageSize(width: w, height: h) : ui.TargetImageSize(width: math.max(1, (w * longSide / m).round()), height: math.max(1, (h * longSide / m).round()));
    }); // It disposes the buffer itself.
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<Plate> fromImage(ui.Image image) async {
    final k = 220 / math.max(image.width, image.height);
    final w = math.max(8, (image.width * k).round()), h = math.max(8, (image.height * k).round());
    final small = await _draw(w, h, (c) {
      final r = Rect.fromLTWH(0, 0, w + .0, h + .0);
      c.saveLayer(r, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5, tileMode: TileMode.clamp));
      c.drawImageRect(image, Offset.zero & Size(image.width + .0, image.height + .0), r, Paint()..filterQuality = FilterQuality.medium);
      c.restore();
    });
    return Plate(image, small);
  }

  /// Dodge in red, burn in green.
  Future<ui.Image> mask(List<Stroke> strokes, Size src) {
    final k = 640 / math.max(src.width, src.height);
    final s = Size(math.max(1, (src.width * k).roundToDouble()), math.max(1, (src.height * k).roundToDouble()));
    return _draw(s.width.toInt(), s.height.toInt(), (c) {
      c.drawColor(const Color(0xFF000000), BlendMode.src);
      for (final x in strokes) {
        final r = x.radius * s.shortestSide;
        c.drawPath(
            strokePath(x.points, s),
            Paint()
              ..color = x.burn ? const Color(0xFF007000) : const Color(0xFF700000)
              ..blendMode = BlendMode.plus
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 1.6
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(.5, r * .4)));
      }
    });
  }

  static Path strokePath(List<Offset> pts, Size s) {
    final p = Path();
    if (pts.isEmpty) return p;
    p.moveTo(pts.first.dx * s.width, pts.first.dy * s.height);
    if (pts.length == 1) p.lineTo(pts.first.dx * s.width + .1, pts.first.dy * s.height);
    for (final o in pts.skip(1)) {
      p.lineTo(o.dx * s.width, o.dy * s.height);
    }
    return p;
  }

  ui.FragmentShader newShader() => _lab.fragmentShader();

  /// The one and only colour path: preview, thumbnail and export all come through here.
  void paint(Canvas canvas, Size size, Plate plate, Edit e, ui.FragmentShader shader, {ui.Image? mask, double time = 0}) {
    final f = e.framed(plate.size);
    double v(Tool t) => e.v(t);
    List<double> h(int b) => [for (var i = 0; i < 3; i++) e.hsl[b * 3 + i] ?? 0];
    Uniforms(shader)
      ..all([size.width, size.height])
      ..film(e.stock, strength: e.strength, character: e.character, warmth: e.warmth)
      ..all([f.width, f.height, e.crop.left, e.crop.top, e.crop.width, e.crop.height])
      ..all([v(Tool.straighten) * Edit.straightenMax, v(Tool.skewX) * .7, v(Tool.skewY) * .7, e.flip ? -1 : 1])
      ..all([(e.turns % 4) + .0, time])
      ..all([v(Tool.exposure), v(Tool.contrast), v(Tool.highlights), v(Tool.shadows)])
      ..all([v(Tool.temp), v(Tool.tint), v(Tool.saturation), v(Tool.skin)])
      ..all([v(Tool.fade), v(Tool.vignette), v(Tool.grain), v(Tool.sharpen)])
      ..all([v(Tool.clarity), v(Tool.halation), v(Tool.shadowTint), v(Tool.highlightTint)])
      ..color(tintColors[e.shadowHue])
      ..color(tintColors[e.highlightHue])
      ..all([for (var b = 0; b < 6; b++) ...h(b)])
      ..all([e.fx.index + .0, e.fxAmount, e.fxSeed, 0])
      ..all([e.leak.index + .0, e.leakAmount, e.leakSeed, e.leakHue])
      ..all([e.dust, e.scratch, e.burnEdge, v(Tool.grainSize)]);
    shader
      ..setImageSampler(0, plate.image, filterQuality: FilterQuality.medium)
      ..setImageSampler(1, plate.blur, filterQuality: FilterQuality.low)
      ..setImageSampler(2, mask ?? _black, filterQuality: FilterQuality.low);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  /// Renders the finished picture, border and words included.
  Future<ui.Image> render(Plate plate, Edit e, {double? longSide, DateTime? date}) async {
    final full = Finish.outer(e.content(plate.size), e.frame);
    final k = longSide == null ? 1.0 : math.min(1.0, longSide / full.longestSide);
    final out = Size(math.max(1, (full.width * k).roundToDouble()), math.max(1, (full.height * k).roundToDouble()));
    final m = e.strokes.isEmpty ? null : await mask(e.strokes, plate.size);
    final sh = newShader();
    try {
      return await _draw(out.width.toInt(), out.height.toInt(), (c) => Finish.paint(c, out, plate, e, sh, mask: m, date: date));
    } finally {
      m?.dispose();
      sh.dispose();
    }
  }

  /// JPEG with the shooting date, and the place only when asked.
  static Future<Uint8List> jpeg(ui.Image image, {int quality = 95, DateTime? taken, (double, double)? place}) async {
    final d = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = image.width, h = image.height;
    final t = TransferableTypedData.fromList([d!.buffer.asUint8List()]);
    return Isolate.run(() {
      final im = img.Image.fromBytes(width: w, height: h, bytes: t.materialize(), numChannels: 4);
      if (taken != null) {
        String p(int v) => v.toString().padLeft(2, '0');
        final at = '${taken.year}:${p(taken.month)}:${p(taken.day)} ${p(taken.hour)}:${p(taken.minute)}:${p(taken.second)}';
        im.exif.imageIfd['DateTime'] = at;
        im.exif.exifIfd[0x9003] = img.IfdValueAscii(at); // DateTimeOriginal, what galleries sort by
        im.exif.imageIfd['Software'] = 'RetroReel';
      }
      if (place != null) {
        img.IfdValueRational dms(double v) {
          final a = v.abs(), m = (a - a.floor()) * 60;
          return img.IfdValueRational.list([img.Rational(a.floor(), 1), img.Rational(m.floor(), 1), img.Rational(((m - m.floor()) * 6000).round(), 100)]);
        }

        im.exif.gpsIfd
          ..[1] = img.IfdValueAscii(place.$1 < 0 ? 'S' : 'N')
          ..[2] = dms(place.$1)
          ..[3] = img.IfdValueAscii(place.$2 < 0 ? 'W' : 'E')
          ..[4] = dms(place.$2);
      }
      return img.encodeJpg(im, quality: quality);
    });
  }
}

/// Borders, date stamp and captions. Drawn with the same code on screen and in the export.
abstract final class Finish {
  static EdgeInsets _pad(Frame f, double s) => switch (f) {
        Frame.none => EdgeInsets.zero,
        Frame.white || Frame.black || Frame.color => EdgeInsets.all(s * .055),
        Frame.instant => EdgeInsets.fromLTRB(s * .06, s * .065, s * .06, s * .23),
        Frame.rebate => EdgeInsets.symmetric(vertical: s * .15, horizontal: s * .03),
        Frame.gallery => EdgeInsets.all(s * .17),
        Frame.super8 => EdgeInsets.fromLTRB(s * .24, s * .05, s * .07, s * .05),
        Frame.cine16 => EdgeInsets.fromLTRB(s * .2, s * .045, s * .2, s * .045),
        Frame.roll120 => EdgeInsets.fromLTRB(s * .05, s * .105, s * .05, s * .105),
        Frame.torn => EdgeInsets.all(s * .075),
      };
  static Size outer(Size content, Frame f) => _pad(f, content.shortestSide).inflateSize(content);

  static Rect inner(Size out, Size content, Frame f) {
    if (f == Frame.none) return Offset.zero & out; // Whole dots only: a rounded size must not leave a pale line at the edge.
    final o = outer(content, f), k = out.width / o.width, p = _pad(f, content.shortestSide);
    return Rect.fromLTWH(p.left * k, p.top * k, content.width * k, content.height * k);
  }

  static void paint(Canvas c, Size out, Plate plate, Edit e, ui.FragmentShader shader, {ui.Image? mask, double time = 0, DateTime? date, bool words = true}) {
    final r = inner(out, e.content(plate.size), e.frame);
    final s = r.shortestSide;
    switch (e.frame) {
      case Frame.none:
        break;
      case Frame.white || Frame.instant || Frame.torn:
        c.drawRect(Offset.zero & out, Paint()..color = const Color(0xFFF6F2EA));
      case Frame.black || Frame.rebate || Frame.super8 || Frame.cine16 || Frame.roll120:
        c.drawRect(Offset.zero & out, Paint()..color = const Color(0xFF0B0A09));
      case Frame.color:
        c.drawRect(Offset.zero & out, Paint()..color = Color(e.frameColor));
      case Frame.gallery:
        c.drawRect(Offset.zero & out, Paint()..color = const Color(0xFFE9E5DD));
        c.drawRect(r.inflate(s * .012).shift(Offset(0, s * .012)),
            Paint()..color = const Color(0x55000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, s * .018));
        c.drawRect(r.inflate(s * .01), Paint()..color = const Color(0xFF171512));
    }
    c.save();
    switch (e.frame) {
      case Frame.super8 || Frame.cine16: // camera gates have round corners
        c.clipRRect(RRect.fromRectAndRadius(r, Radius.circular(s * .045)));
      case Frame.torn:
        c.clipPath(_tear(r, s));
      default:
        c.clipRect(r);
    }
    c.translate(r.left, r.top);
    Lab.I.paint(c, r.size, plate, e, shader, mask: mask, time: time);
    if (e.stamp) _stamp(c, r.size, date ?? DateTime.now());
    if (words) {
      for (final t in e.captions) {
        caption(c, r.size, t);
      }
    }
    c.restore();
    switch (e.frame) {
      case Frame.rebate:
        _rebate(c, out, r, e);
      case Frame.super8:
        _hole(c, Offset(r.left * .46, r.center.dy), Size(s * .13, s * .17));
      case Frame.cine16:
        for (final x in [r.left * .46, out.width - r.left * .46]) {
          for (final y in [r.top + s * .06, r.bottom - s * .06]) {
            _hole(c, Offset(x, y), Size(s * .1, s * .072));
          }
        }
        _edge(c, 'RETROREEL 16   ${e.stock?.iso ?? 400}', s * .045, Offset(out.width - r.left * .46, r.center.dy), turn: true);
      case Frame.roll120:
        final h = r.top;
        _edge(c, '${Film.big(e.stock?.name ?? 'RetroReel')} ${e.stock?.iso ?? 400}', h * .4, Offset(r.left + s * .2, out.height - h * .5));
        _edge(c, '7', h * .52, Offset(r.right - s * .1, out.height - h * .5));
        _edge(c, '6A', h * .4, Offset(r.right - s * .12, h * .5));
      default:
        break;
    }
  }

  static void _hole(Canvas c, Offset at, Size z) =>
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: z.width, height: z.height), Radius.circular(z.shortestSide * .2)), Paint()..color = const Color(0xFFF3EFE6));

  static void _edge(Canvas c, String t, double size, Offset at, {bool turn = false}) {
    final tp = text(t, size, const Color(0xFFF2953A));
    c.save();
    c.translate(at.dx, at.dy);
    if (turn) c.rotate(math.pi / 2);
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    c.restore();
  }

  /// A print torn out by hand. The same tear every time, so preview and export agree.
  static Path _tear(Rect r, double s) {
    final rnd = math.Random(7), p = Path()..moveTo(r.left, r.top);
    void side(Offset a, Offset b, Offset inward) {
      final n = ((b - a).distance / (s * .022)).round();
      var d = 0.0;
      for (var i = 1; i <= n; i++) {
        d = (d + (rnd.nextDouble() - .5) * .016).clamp(0, .034);
        final o = Offset.lerp(a, b, i / n)! + inward * (s * (d + rnd.nextDouble() * .005));
        p.lineTo(o.dx, o.dy);
      }
    }

    side(r.topLeft, r.topRight, const Offset(0, 1));
    side(r.topRight, r.bottomRight, const Offset(-1, 0));
    side(r.bottomRight, r.bottomLeft, const Offset(0, -1));
    side(r.bottomLeft, r.topLeft, const Offset(1, 0));
    return p..close();
  }

  static void _rebate(Canvas c, Size out, Rect r, Edit e) {
    final h = r.top, w = h * .34, gap = h * .62, y = h * .17;
    final hole = Paint()..color = const Color(0xFFF3EFE6);
    for (var x = gap * .4; x < out.width; x += gap) {
      for (final yy in [y, out.height - y - h * .42]) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, yy, w, h * .42), Radius.circular(h * .07)), hole);
      }
    }
    final name = Film.big(e.stock?.name ?? 'RetroReel');
    final tp = text('$name ${e.stock?.iso ?? 400}      12A      RETROREEL      13', h * .25, const Color(0xFFF2953A));
    tp.paint(c, Offset(r.left + h * .3, h * .66));
  }

  static void _stamp(Canvas c, Size s, DateTime d) {
    String p(int v) => v.toString().padLeft(2, '0');
    final k = s.shortestSide * .046;
    final t = "'${p(d.year % 100)}  ${p(d.month)}  ${p(d.day)}";
    for (final (blur, color) in [(k * .32, const Color(0xAAFF3C00)), (0.0, const Color(0xFFFFA04A))]) {
      final tp = TextPainter(
          text: TextSpan(
              text: t,
              style: TextStyle(
                  fontFamily: 'Saira',
                  fontWeight: FontWeight.w700,
                  letterSpacing: k * .1,
                  fontSize: k,
                  foreground: Paint()
                    ..color = color
                    ..maskFilter = blur == 0 ? null : MaskFilter.blur(BlurStyle.normal, blur))),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(c, Offset(s.width - tp.width - k * 1.2, s.height - tp.height - k * .8));
    }
  }

  /// Chinese and Japanese share characters but draw them differently.
  static Locale? locale;
  static List<String>? fonts;
  static final _strong = RegExp(r'\p{L}', unicode: true), _fromRight = RegExp('[\u0590-\u08FF\uFB1D-\uFEFC]');

  static TextPainter text(String t, double size, Color color, {int font = 0, int align = 1, double max = double.infinity}) => TextPainter(
      text: TextSpan(
          text: t,
          locale: locale,
          style: TextStyle(
              fontFamilyFallback: fonts,
              fontFamily: font == 0 ? 'Saira' : 'BeVietnam',
              fontWeight: font == 2 ? FontWeight.w400 : (font == 0 ? FontWeight.w700 : FontWeight.w600),
              fontSize: size,
              height: 1.12,
              color: color)),
      textAlign: const [TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.justify][align],
      textDirection: _fromRight.hasMatch(_strong.firstMatch(t)?[0] ?? '') ? TextDirection.rtl : TextDirection.ltr)
    ..layout(maxWidth: max);

  static Size captionSize(Size s, Caption t) => text(t.shown, t.size * s.shortestSide, Color(t.color), font: t.font, align: t.align, max: s.width * .92).size;

  static void caption(Canvas c, Size s, Caption t) {
    final tp = text(t.shown, t.size * s.shortestSide, Color(t.color), font: t.font, align: t.align, max: s.width * .92);
    c.save();
    c.translate(t.pos.dx * s.width, t.pos.dy * s.height);
    c.rotate(t.angle);
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    c.restore();
  }
}
