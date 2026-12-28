import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';

import '../../data/library.dart';
import '../../engine/lab.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import '../words.dart';

/// The sealed roll goes through the tray, one sheet at a time.
class DevelopRoom extends StatefulWidget {
  const DevelopRoom({super.key});
  @override
  State<DevelopRoom> createState() => _DevelopRoomState();
}

class _DevelopRoomState extends State<DevelopRoom> with SingleTickerProviderStateMixin {
  final _shader = Lab.I.develop.fragmentShader();
  late final List<Photo> _roll = context.library.latent.reversed.toList();
  late final Ticker _ticker = createTicker(_tick);
  final _now = ValueNotifier(0.0);
  int _i = 0;
  double _progress = 0, _last = 0, _force = 0;
  Offset _touch = const Offset(.5, .5);
  ui.Image? _im;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
    _ticker.start();
  }

  Future<void> _load() async {
    if (_roll.isEmpty) return;
    final lib = context.library, i = _i;
    ui.Image? next;
    try {
      next = await lib.still(_roll[i], side: 1100);
    } catch (_) {
      // A ruined frame still leaves the roll, so it can be seen and thrown away.
      lib.develop(_roll[i].id);
    }
    if (!mounted || i != _i) return next?.dispose();
    final old = _im;
    setState(() {
      _im = next;
      _failed = next == null;
      _progress = 0;
    });
    old?.dispose();
  }

  void _tick(Duration d) {
    final t = d.inMicroseconds / 1e6, dt = math.min(.05, t - _last);
    _last = t;
    // Rocking the phone or stroking the paper hurries the chemistry along.
    final rock = Tilt.I.value.distance;
    if (_im != null && _progress < 1) {
      final before = _progress;
      _progress = calmOf(context) ? 1 : math.min(1, _progress + dt * (.16 + rock * .35 + _force * .3));
      if (before < 1 && _progress >= 1) {
        Feel.clunk();
        context.library.develop(_roll[_i].id);
        setState(() {});
      }
    }
    _force *= math.exp(-dt * 1.4);
    _now.value = t;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shader.dispose();
    _now.dispose();
    _im?.dispose();
    super.dispose();
  }

  void _next() {
    if (_progress < 1 && !_failed) return; // A second tap on a button that is fading out.
    if (_i + 1 >= _roll.length) return closeRoom(context);
    final old = _im;
    setState(() {
      _i++;
      _im = null;
      _progress = 0;
      _failed = false;
    });
    old?.dispose();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final done = _progress >= 1 || _failed, last = _i + 1 >= _roll.length;
    return Theme(
        data: hienTheme(),
        child: Scaffold(
            body: Tray(
                light: .55,
                child: SafeArea(
                    child: _roll.isEmpty
                        ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Text('Không còn cuộn nào chờ tráng.', style: T.body), TextButton(onPressed: () => closeRoom(context), child: const Text('Về bàn soi'))]))
                        : Column(children: [
                            Row(children: [
                              const SizedBox(width: 8),
                              RoundIcon(Icons.close_rounded, 'Đóng', () => closeRoom(context)),
                              const Spacer(),
                              Text('${_i + 1}/${_roll.length}', style: T.dial),
                              const SizedBox(width: 20),
                            ]),
                            Expanded(
                                child: Center(
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                                        child: _failed
                                            ? const Text('Tấm này bị hỏng, không đọc được.', style: T.body)
                                            : _im == null
                                                ? const SizedBox()
                                                : AspectRatio(
                                                    aspectRatio: _im!.width / _im!.height,
                                                    child: LayoutBuilder(
                                                        builder: (_, b) => Listener(
                                                            onPointerMove: (e) {
                                                              _touch = Offset(e.localPosition.dx / b.maxHeight, e.localPosition.dy / b.maxHeight);
                                                              _force = math.min(1, _force + .12);
                                                            },
                                                            onPointerDown: (e) {
                                                              _touch = Offset(e.localPosition.dx / b.maxHeight, e.localPosition.dy / b.maxHeight);
                                                              _force = 1;
                                                            },
                                                            child: DecoratedBox(
                                                                decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x88000000), blurRadius: 30, offset: Offset(0, 14))]),
                                                                child: CustomPaint(size: Size.infinite, painter: _Develop(_shader, _now, () => (_progress, _touch, _force), _im!))))))))),
                            SizedBox(
                                height: 116,
                                child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 260),
                                    child: done
                                        ? Row(key: const ValueKey(1), mainAxisAlignment: MainAxisAlignment.center, children: [
                                            RoundIcon(context.library.byId(_roll[_i].id)?.loved == true ? Icons.favorite_rounded : Icons.favorite_border_rounded, 'Yêu thích', () {
                                              if (_progress < 1) return;
                                              context.library.love(_roll[_i].id);
                                              setState(() {});
                                            }),
                                            const SizedBox(width: 18),
                                            FilledButton(onPressed: _next, child: Text(last ? 'Đặt lên bàn soi' : 'Tấm tiếp theo')),
                                          ])
                                        : const Padding(
                                            key: ValueKey(2),
                                            padding: EdgeInsets.symmetric(horizontal: 40, vertical: 18),
                                            child: Text('Lắc nhẹ máy hoặc vuốt lên tờ giấy để thuốc ngấm nhanh hơn.', textAlign: TextAlign.center, style: T.body)))),
                          ])))));
  }
}

class _Develop extends CustomPainter {
  _Develop(this.shader, ValueNotifier<double> t, this.state, this.im)
      : _t = t,
        super(repaint: t);
  final ui.FragmentShader shader;
  final ValueNotifier<double> _t;
  final (double, Offset, double) Function() state;
  final ui.Image im;
  @override
  void paint(Canvas c, Size s) {
    final (p, o, f) = state();
    final tilt = Tilt.I.value;
    Uniforms(shader).all([s.width, s.height, p, _t.value, tilt.dx, tilt.dy, o.dx, o.dy, f]);
    shader.setImageSampler(0, im, filterQuality: FilterQuality.medium);
    c.drawRect(Offset.zero & s, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_Develop o) => o.im != im;
}
