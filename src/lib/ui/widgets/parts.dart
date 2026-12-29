import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:sensors_plus/sensors_plus.dart';

import '../../data/lens.dart';
import '../../domain/film.dart';
import '../../engine/lab.dart';
import '../theme.dart';
import '../words.dart';

/// Phone tilt, smoothed. Every shiny thing in the app listens to this one value.
class Tilt extends ValueNotifier<Offset> {
  Tilt._() : super(Offset.zero);
  static final I = Tilt._();
  StreamSubscription<AccelerometerEvent>? _sub;
  Offset? _rest;
  int _lay = 0;

  /// How the phone is held, though the screen itself never turns. Lying flat, it keeps the last answer.
  DeviceOrientation side = DeviceOrientation.portraitUp;

  void start() {
    if (_sub != null) return;
    try {
      _sub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
        side = heldAs(e.x, e.y) ?? side;
        final lie = Lens.screen.value?.index ?? 0;
        if (lie != _lay) _rest = null; // The screen turned: this is the new way of holding it.
        _lay = lie;
        final up = onScreen(Offset(e.x, e.y), lie), raw = Offset(-up.dx / 9.8, up.dy / 9.8);
        _rest = _rest == null ? raw : Offset.lerp(_rest, raw, .004);
        final d = raw - _rest!;
        final next = Offset.lerp(value, Offset(d.dx.clamp(-.6, .6), d.dy.clamp(-.6, .6)), .12)!;
        if ((next - value).distanceSquared > 2e-6) value = next;
      }, onError: (_) => stop());
    } catch (_) {
      _sub = null;
    }
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _rest = null;
  }
}

/// What the sensor feels in the axes of the phone, told in those of a screen that lies [quarters] to the left.
Offset onScreen(Offset v, int quarters) {
  for (var i = 0; i < quarters; i++) {
    v = Offset(-v.dy, v.dx);
  }
  return v;
}

/// Where a mark on the finder, in fractions of it, goes when the screen turns [quarters] further.
Offset? markAfter(Offset? p, int quarters) {
  for (var i = 0; p != null && i < quarters; i++) {
    p = Offset(p.dy, 1 - p.dx);
  }
  return p;
}

DeviceOrientation? heldAs(double x, double y) {
  final a = x.abs(), b = y.abs();
  if (a > 5 && a > b * 1.4) return x > 0 ? DeviceOrientation.landscapeLeft : DeviceOrientation.landscapeRight;
  if (b > 5 && b > a * 1.4) return y > 0 ? DeviceOrientation.portraitUp : DeviceOrientation.portraitDown;
  return null;
}

/// Press feedback plus a real accessibility label.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, required this.onTap, this.onLong, this.label, this.scale = .94, this.selected});
  final Widget child;
  final VoidCallback? onTap, onLong;
  final String? label;
  final double scale;
  final bool? selected;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;
  void _set(bool v) => mounted && _down != v ? setState(() => _down = v) : null;
  @override
  Widget build(BuildContext context) => Semantics(
      container: true,
      button: true,
      enabled: widget.onTap != null,
      selected: widget.selected,
      label: widget.label == null ? null : trIn(context, widget.label!),
      excludeSemantics: widget.label != null,
      onTap: widget.onTap,
      onLongPress: widget.onLong,
      child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onTap == null ? null : (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          onTap: widget.onTap == null
              ? null
              : () {
                  Feel.tap();
                  widget.onTap!();
                },
          onLongPress: widget.onLong == null
              ? null
              : () {
                  _set(false);
                  Feel.clunk();
                  widget.onLong!();
                },
          child: AnimatedScale(
              scale: _down ? widget.scale : 1,
              duration: Duration(milliseconds: _down ? 70 : 320),
              curve: _down ? Curves.easeOut : Curves.easeOutBack,
              child: widget.child)));
}

class RoundIcon extends StatelessWidget {
  const RoundIcon(this.icon, this.label, this.onTap, {super.key, this.on = false, this.dark = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on, dark;
  @override
  Widget build(BuildContext context) => Tooltip(
      message: trIn(context, label),
      excludeFromSemantics: true,
      child: Press(
          label: label,
          onTap: onTap,
          selected: on ? true : null,
          child: SizedBox.square(
              dimension: 48,
              child: Center(
                  child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: on ? context.room.primary : (dark ? const Color(0x99000000) : context.well)),
                      child: Icon(icon, size: 21, color: on ? context.room.onPrimary : (dark ? C.paper : context.fg).withValues(alpha: onTap == null ? .35 : 1)))))));
}

/// Label art for each cassette, painted once and wrapped round the cylinder by the shader.
abstract final class Labels {
  static final _cache = <String, ui.Image>{};
  static const w = 924.0, h = 400.0;

  static ui.Image of(Film dipped) => _cache.putIfAbsent('${Words.tongue} ${dipped.base}', () {
        final f = Film.byId(dipped.base) ?? dipped; // The box says what the maker printed on it, whatever the bath.
        final r = ui.PictureRecorder();
        paint(Canvas(r), f);
        final p = r.endRecording();
        final im = p.toImageSync(w.toInt(), h.toInt());
        p.dispose();
        return im;
      });

  static void paint(Canvas c, Film f) {
    c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = f.a);
    final onA = f.a.computeLuminance() > .3 ? const Color(0xFF17110F) : const Color(0xFFF8F3EA);
    final onB = f.b.computeLuminance() > .3 ? const Color(0xFF17110F) : const Color(0xFFF8F3EA);
    for (final cx in [0.0, w / 2, w]) {
      c.save();
      c.translate(cx, 0);
      switch (f.family) {
        case Family.street:
          c.drawRect(const Rect.fromLTRB(-231, 250, 231, h), Paint()..color = f.b);
        case Family.sun:
          c.drawCircle(const Offset(70, 330), 150, Paint()..color = f.b);
        case Family.face:
          c.drawOval(const Rect.fromLTRB(-190, 210, 190, 520), Paint()..color = f.b);
        case Family.night:
          for (var i = 0; i < 6; i++) {
            c.drawRect(Rect.fromLTWH(-231, 232 + i * 29, 462, 7.0 + i * 3), Paint()..color = f.b);
          }
        case Family.mono:
          for (var i = 0; i < 7; i++) {
            c.drawRect(Rect.fromLTWH(-231 + i * 66, 270, 66, h), Paint()..color = Color.lerp(f.a, f.b, i / 6)!);
          }
        case Family.past:
          for (var i = 0; i < 3; i++) {
            c.drawRect(Rect.fromLTRB(-231, 240 + i * 34, 231, 262 + i * 34), Paint()..color = Color.lerp(f.b, f.a, i * .3)!);
          }
        case Family.odd:
          c.drawPath(Path()..addPolygon(const [Offset(-231, 400), Offset(231, 190), Offset(231, 400)], true), Paint()..color = f.b);
      }
      final words = Film.big(f.name).split(' ');
      final two = words.length > 1 && f.name.length > 7;
      final cut = (words.length / 2).ceil();
      final t = two ? '${words.take(cut).join(' ')}\n${words.skip(cut).join(' ')}' : words.join(' ');
      var size = two ? 104.0 : 150.0;
      TextPainter tp;
      do {
        tp = Finish.text(t, size, onA);
        size *= .93;
      } while (tp.width > 296);
      tp.paint(c, Offset(-tp.width / 2, (two ? 122 : 128) - tp.height / 2));
      final low = f.family == Family.sun ? onA : (f.family == Family.mono || f.family == Family.night ? onA : onB);
      Finish.text('${f.iso}', 92, f.family == Family.night ? onA : low).paint(c, const Offset(-160, 296));
      Finish.text('REEL 135-36', 30, low, font: 1).paint(c, const Offset(-30, 350));
      c.restore();
    }
    // Contact blocks on the back seam.
    for (final x in [w / 4, w * 3 / 4]) {
      final code = f.id.hashCode;
      for (var i = 0; i < 12; i++) {
        c.drawRect(Rect.fromLTWH(x - 34 + (i % 2) * 34, 60 + (i ~/ 2) * 46, 32, 44), Paint()..color = (code >> i) & 1 == 1 ? const Color(0xFFD8D6D2) : const Color(0xFF0D0D0D));
      }
    }
  }
}

class CanisterPainter extends CustomPainter {
  CanisterPainter(this.film, this.shader, {this.yaw = 0, this.pitch = .16, this.pull = .5, this.light = 1, super.repaint});
  final Film film;
  final ui.FragmentShader shader;
  final double yaw, pitch, pull, light;
  @override
  void paint(Canvas canvas, Size size) {
    final t = Tilt.I.value;
    Uniforms(shader)
      ..all([size.width, size.height, yaw + t.dx * .5, pitch + t.dy * .25, t.dx, t.dy, pull, light])
      ..color(film.isMono ? const Color(0xFF3A3F47) : const Color(0xFF6E3A22));
    shader.setImageSampler(0, Labels.of(film), filterQuality: FilterQuality.medium);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(CanisterPainter o) => o.film != film || o.yaw != yaw || o.pitch != pitch || o.pull != pull || o.light != light;
}

class Canister extends StatefulWidget {
  const Canister(this.film, {super.key, this.yaw = 0, this.pitch = .16, this.pull = .5, this.light = 1});
  final Film film;
  final double yaw, pitch, pull, light;
  @override
  State<Canister> createState() => _CanisterState();
}

class _CanisterState extends State<Canister> {
  final _shader = Lab.I.canister.fragmentShader();
  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
      child: CustomPaint(
          size: Size.infinite,
          painter: CanisterPainter(widget.film, _shader, yaw: widget.yaw, pitch: widget.pitch, pull: widget.pull, light: widget.light, repaint: calmOf(context) ? null : Tilt.I)));
}

/// The rack: cassettes stand on a turntable. Swipe to choose, pull up to draw film out.
class FilmRack extends StatefulWidget {
  const FilmRack({super.key, required this.films, required this.selected, required this.onSelect, this.pull = .5, this.onPull, this.onPullEnd, this.fraction = .36, this.onTapSelected, this.onSettled});
  final List<Film?> films;
  final String? selected;
  final ValueChanged<Film?> onSelect;
  final double pull, fraction;
  final ValueChanged<double>? onPull;
  final VoidCallback? onPullEnd;
  final VoidCallback? onTapSelected;

  /// The rack came to rest; [onSelect] hears every film that goes by.
  final VoidCallback? onSettled;
  @override
  State<FilmRack> createState() => _FilmRackState();
}

class _FilmRackState extends State<FilmRack> {
  late PageController _c;
  int _at(String? id) => math.max(0, widget.films.indexWhere((f) => f?.id == id));
  int _target = -1;
  bool _quiet = false;

  @override
  void initState() {
    super.initState();
    _c = PageController(viewportFraction: widget.fraction, initialPage: _at(widget.selected));
  }

  @override
  void didUpdateWidget(FilmRack old) {
    super.didUpdateWidget(old);
    final i = _at(widget.selected);
    if (_c.hasClients && _target != i && (_c.page! - i).abs() > .6 && !_c.position.isScrollingNotifier.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_c.hasClients) return;
        _quiet = true; // Nobody chose this one by hand.
        _c.jumpToPage(i);
        _quiet = false;
      });
    }
    _target = -1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (acrossOf(context) == 3) return _rack();
    // On a wide screen the neighbours stand far apart: they fade out instead of leaving a sliver at the edge.
    return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)], stops: [.01, .09, .91, .99]).createShader(r),
        child: _rack());
  }

  double _pulled = 0; // Several moves may come before the next frame.
  Widget _rack() => GestureDetector(
      onVerticalDragStart: widget.onPull == null ? null : (_) => _pulled = widget.pull,
      onVerticalDragUpdate: widget.onPull == null ? null : (d) => widget.onPull!(_pulled = (_pulled - d.delta.dy / 160).clamp(0, 1)),
      onVerticalDragEnd: widget.onPull == null ? null : (_) => widget.onPullEnd?.call(),
      child: NotificationListener<ScrollEndNotification>(
          onNotification: (_) {
            if (!_quiet) widget.onSettled?.call();
            return false;
          },
          child: PageView.builder(
          controller: _c,
          itemCount: widget.films.length,
          onPageChanged: (i) {
            if (_quiet) return;
            Feel.tick();
            _target = i;
            widget.onSelect(widget.films[i]);
          },
          itemBuilder: (context, i) {
            final f = widget.films[i];
            void tap(double a) => a < .5 ? widget.onTapSelected?.call() : _c.animateToPage(i, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
            return AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final page = _c.hasClients && _c.position.haveDimensions ? _c.page! : _c.initialPage + .0;
                  final d = i - page, a = d.abs().clamp(0.0, 2.0);
                  final body = f == null
                      ? const _Bare()
                      : Canister(f, yaw: -d * 1.5 - .22, pull: a < .5 ? widget.pull * (1 - a * 2) : 0, light: 1 - .42 * a.clamp(0, 1));
                  return Semantics(
                      button: true,
                      selected: a < .5,
                      label: tr(f == null ? 'Không phim' : 'Phim ${f.name}, ISO ${f.iso}. ${f.note}'),
                      excludeSemantics: true,
                      onTap: () => tap(a),
                      child: GestureDetector(
                          onTap: () => tap(a),
                          child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, .0016)
                                ..translateByDouble(0, 0, 90 * a, 1)
                                ..rotateY(d * .22),
                              child: Transform.scale(scale: 1.18 - .3 * a.clamp(0, 1), child: body))));
                });
          })));
}

class _Bare extends StatelessWidget {
  const _Bare();
  @override
  Widget build(BuildContext context) => Center(
      child: AspectRatio(
          aspectRatio: .62,
          child: FractionallySizedBox(
              heightFactor: .66,
              child: DecoratedBox(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0x66FFFFFF), width: 1.4)),
                  child: const Padding(padding: EdgeInsets.all(6), child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text('Mộc', style: T.title))))))));
}

/// Knurled ring, like the one on a lens. One gesture for every number in the app.
class Ring extends StatefulWidget {
  const Ring({super.key, required this.value, required this.onChanged, this.onEnd, this.min = -1, this.max = 1, this.zero = 0, this.label = '', this.show});
  final double value, min, max, zero;
  final ValueChanged<double> onChanged;
  final VoidCallback? onEnd;
  final String label;
  final String Function(double)? show;
  @override
  State<Ring> createState() => _RingState();
}

class _RingState extends State<Ring> with SingleTickerProviderStateMixin {
  double? _live;
  double? _raw; // Where the finger is, before the notch at the middle holds it.
  int _notch = 0;
  double get _v => _live ?? widget.value;
  String _text(double v) {
    if (widget.show != null) return widget.show!(v);
    final n = (v * 100).round();
    return n > 0 && widget.min < 0 ? '+$n' : '$n';
  }

  void _move(double v) {
    v = _raw = v.clamp(widget.min, widget.max);
    final span = (widget.max - widget.min).abs();
    if ((v - widget.zero).abs() < span * .008) v = widget.zero;
    final n = (v / span * 40).round();
    if (n != _notch) {
      _notch = n;
      v == widget.zero ? Feel.tap() : Feel.tick();
    }
    setState(() => _live = v);
    widget.onChanged(v);
  }

  void _done() {
    setState(() => _live = _raw = null);
    widget.onEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final span = widget.max - widget.min;
    void step(double k) {
      _move(_v + span * k);
      _done();
    }

    return Semantics(
        slider: true,
        label: trIn(context, widget.label),
        value: tr(_text(_v)),
        increasedValue: _text((_v + span * .05).clamp(widget.min, widget.max)),
        decreasedValue: _text((_v - span * .05).clamp(widget.min, widget.max)),
        onIncrease: () => step(.05),
        onDecrease: () => step(-.05),
        excludeSemantics: true,
        child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (d) => _move((_raw ?? _v) - d.delta.dx / 340 * span),
            onHorizontalDragEnd: (_) => _done(),
            onHorizontalDragCancel: _done,
            onDoubleTap: () {
              _move(widget.zero);
              _done();
            },
            child: SizedBox(
                height: 76,
                width: double.infinity,
                child: CustomPaint(
                    painter: _RingPainter((_v - widget.min) / span, (widget.zero - widget.min) / span),
                    child: Align(alignment: Alignment.topCenter, child: Text(_text(_v), style: T.dial))))));
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.t, this.zero);
  final double t, zero;
  @override
  void paint(Canvas c, Size s) {
    const top = 38.0;
    final r = Rect.fromLTRB(0, top, s.width, s.height);
    c.drawRect(
        r,
        Paint()
          ..shader = const LinearGradient(colors: [Color(0x00000000), Color(0xFF2E2E2E), Color(0xFF4A4A4A), Color(0xFF2E2E2E), Color(0x00000000)]).createShader(r));
    // Ridges sit on a cylinder, so they crowd together toward the edges.
    final mid = s.width / 2, rad = s.width * .62;
    for (var i = -10; i <= 110; i++) {
      final a = (i / 100 - t) * 2.9;
      if (a.abs() > 1.05) continue;
      final x = mid + math.sin(a) * rad, k = math.cos(a);
      if (x < 0 || x > s.width) continue;
      final major = i % 10 == 0, out = i < 0 || i > 100;
      if (out) continue;
      final isZero = i == (zero * 100).round();
      c.drawLine(
          Offset(x, isZero ? top + 3 : (major ? top + 8 : top + 14)),
          Offset(x, s.height - (major ? 4 : 9)),
          Paint()
            ..strokeWidth = isZero ? 2.6 : (major ? 1.7 : 1.1)
            ..color = (isZero ? C.red : C.paper).withValues(alpha: (k - .42).clamp(0, .6) * (major || isZero ? 1.6 : .8)));
    }
    c.drawPath(
        Path()
          ..moveTo(mid - 6, top - 4)
          ..lineTo(mid + 6, top - 4)
          ..lineTo(mid, top + 4)
          ..close(),
        Paint()..color = C.paper);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.t != t || o.zero != zero;
}

/// Red light over liquid. Touch it and it ripples.
class Tray extends StatefulWidget {
  const Tray({super.key, this.child, this.light = 1});
  final Widget? child;
  final double light;
  @override
  State<Tray> createState() => _TrayState();
}

class _TrayState extends State<Tray> with SingleTickerProviderStateMixin {
  final _shader = Lab.I.tray.fragmentShader();
  final _t = ValueNotifier(0.0);
  late final Ticker _ticker;
  Offset _touch = const Offset(.5, .5);
  double _force = 0, _last = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      final now = d.inMicroseconds / 1e6;
      _force *= math.exp(-(now - _last) * .9);
      _last = now;
      _t.value = now;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final run = !calmOf(context);
    if (run && !_ticker.isActive) _ticker.start();
    if (!run && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _t.dispose();
    _shader.dispose();
    super.dispose();
  }

  void _poke(Offset p, double w) {
    _touch = p / w;
    _force = math.min(1, _force + .5);
  }

  @override
  Widget build(BuildContext context) => bars(true, LayoutBuilder(
      builder: (_, b) => Listener(
          onPointerDown: (e) => _poke(e.localPosition, b.maxWidth),
          onPointerMove: (e) => _poke(e.localPosition, b.maxWidth),
          child: Stack(fit: StackFit.passthrough, children: [
            Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _TrayPainter(_shader, _t, () => (_touch, _force), widget.light)))),
            ?widget.child,
          ]))));
}

class _TrayPainter extends CustomPainter {
  _TrayPainter(this.shader, this.t, this.touch, this.light) : super(repaint: t);
  final ui.FragmentShader shader;
  final ValueNotifier<double> t;
  final (Offset, double) Function() touch;
  final double light;
  @override
  void paint(Canvas c, Size s) {
    final (p, f) = touch();
    Uniforms(shader).all([s.width, s.height, t.value, Tilt.I.value.dx, Tilt.I.value.dy, light, p.dx, p.dy, f]);
    c.drawRect(Offset.zero & s, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_TrayPainter o) => o.light != light;
}

/// A sheet of photo paper that hangs in space and catches the light.
class PrintCard extends StatelessWidget {
  const PrintCard({super.key, required this.child, this.lean = 0});
  final Widget child;
  final double lean;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: Tilt.I,
      child: child,
      builder: (_, t, child) {
        if (calmOf(context)) t = Offset.zero;
        return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .0014)
              ..rotateX(t.dy * .5)
              ..rotateY(-t.dx * .7)
              ..rotateZ(lean),
            child: DecoratedBox(
                decoration: const BoxDecoration(color: Color(0xFFF7F3EB), boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 34, offset: Offset(0, 22))]),
                child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Stack(children: [
                      child!,
                      Positioned.fill(
                          child: IgnorePointer(
                              child: DecoratedBox(
                                  decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                          begin: Alignment(-1.4 + t.dx * 3, -1),
                                          end: Alignment(1 + t.dx * 3, 1),
                                          stops: const [.32, .47, .6],
                                          colors: const [Color(0x00FFFFFF), Color(0x26FFFFFF), Color(0x00FFFFFF)]))))),
                    ]))));
      });
}

Widget thumbOf(File f, {BoxFit fit = BoxFit.cover}) =>
    Image.file(f, fit: fit, gaplessPlayback: true, errorBuilder: (_, _, _) => const ColoredBox(color: C.booth2, child: Center(child: Icon(Icons.broken_image_outlined, color: C.mute))));

class Chips<X> extends StatelessWidget {
  const Chips({super.key, required this.items, required this.value, required this.label, required this.onTap, this.ink, this.spread = false, this.padding = const EdgeInsets.symmetric(horizontal: 16)});
  final List<X> items;

  /// All at once on several lines, instead of one line that scrolls.
  final bool spread;
  final X value;
  final String Function(X) label;
  final ValueChanged<X> onTap;
  final Color? ink;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => spread
      ? Padding(padding: padding, child: Wrap(spacing: 22, children: [for (final x in items) SizedBox(height: 48, child: _chip(context, x))]))
      : SizedBox(
          height: 48,
          child: ListView.separated(
              scrollDirection: Axis.horizontal, padding: padding, itemCount: items.length, separatorBuilder: (_, _) => const SizedBox(width: 20), itemBuilder: (c, i) => _chip(c, items[i])));

  Widget _chip(BuildContext context, X x) {
    final on = x == value, ink = this.ink ?? context.fg;
    return Press(
        label: label(x),
        selected: on,
        onTap: () => onTap(x),
        child: Center(
            widthFactor: 1,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(label(x), style: T.label.copyWith(fontSize: 15, color: on ? ink : ink.withValues(alpha: .62), fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
              const SizedBox(height: 4),
              AnimatedContainer(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, height: 2.5, width: on ? 18 : 0, color: context.room.primary),
            ])));
  }
}

/// A quick look without leaving the page: anywhere closes it.
void quickLook(BuildContext c, double aspect, Widget child) {
  Feel.tap();
  showGeneralDialog<void>(
      context: c,
      barrierDismissible: true,
      barrierLabel: tr('Đóng xem nhanh'),
      barrierColor: const Color(0xDD0B0505),
      transitionDuration: const Duration(milliseconds: 240),
      transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .9, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child)),
      pageBuilder: (c, _, _) => SafeArea(
          child: Center(
              child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: GestureDetector(onTap: () => closeRoom(c), behavior: HitTestBehavior.opaque, child: AspectRatio(aspectRatio: aspect, child: IgnorePointer(child: child)))))));
}

/// Pictures in a row: three on a phone, more on an opened one or a tablet.
int acrossOf(BuildContext c) => switch (MediaQuery.sizeOf(c).width) { < 600 => 3, < 800 => 4, _ => 5 };

/// Keeps what scrolls out from under the clock and battery of phones that show them at the side.
class Sides extends StatelessWidget {
  const Sides(this.child, {super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(top: false, bottom: false, child: child);
}

class Bar extends StatelessWidget implements PreferredSizeWidget {
  const Bar(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;
  @override
  Size get preferredSize => const Size.fromHeight(60);
  @override
  Widget build(BuildContext context) => SafeArea(
      bottom: false,
      child: SizedBox(
          height: 60,
          child: Row(children: [
            const SizedBox(width: 8),
            RoundIcon(Icons.arrow_back_rounded, 'Quay lại', () => Navigator.maybePop(context)),
            const SizedBox(width: 8),
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.title.copyWith(fontSize: 22))),
            ...actions,
            const SizedBox(width: 10),
          ])));
}
