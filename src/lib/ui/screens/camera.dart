import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show DeviceOrientation;

import '../../data/lens.dart';
import '../../data/library.dart';
import '../../data/phone.dart';
import '../../domain/clip.dart';
import '../../domain/edit.dart';
import '../../domain/film.dart';
import '../../engine/lab.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'shelf.dart';
import 'viewer.dart';
import '../words.dart';

enum Shot {
  photo('Ảnh'),
  video('Video'),
  loop('Vòng lặp');

  const Shot(this.label);
  final String label;
}

class CameraRoom extends StatefulWidget implements Booth {
  const CameraRoom({super.key});
  @override
  State<CameraRoom> createState() => _CameraRoomState();
}

class _CameraRoomState extends State<CameraRoom> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  List<CameraDescription> _cams = const [];
  CameraController? _c;
  String? _trouble;
  bool _denied = false;
  int _which = 0;
  Shot _mode = Shot.photo;
  FlashMode _flash = FlashMode.off;
  bool _leaving = false, _more = false;
  int _timer = 0, _count = 0, _grid = 1, _dial = 0;
  double _zoom = 1, _minZoom = 1, _maxZoom = 1, _zoomFrom = 1, _ev = 0, _minEv = 0, _maxEv = 0, _wb = 0;
  Offset? _focus, _meter;
  bool _locked = false, _dials = false, _busy = false, _blink = false, _silent = false;
  bool _snapping = false, _away = false, _reopen = false;
  int _countdown = 0;
  Future<void>? _cutting, _closing;
  Future<(double, double)?>? _spot;
  bool _starting = false, _let = false; // The recorder takes a moment to start; a finger can be gone by then.
  Stopwatch? _since; // Not the clock on the wall: that one can jump.
  Timer? _limit;
  Photo? _last;
  int _opening = 0;
  (int, int, int, int)? _range;
  int? _iso, _ns; // set by hand; null while the camera meters by itself
  bool _eyes = false, _telling = false, _tellAgain = false;
  Offset? _faceAt;
  DateTime _touched = DateTime(0);
  late final _shader = Lab.I.live.fragmentShader();
  late final Ticker _ticker = createTicker((d) {
    _time.value = d.inMilliseconds / 1000;
    if (Platform.isIOS) _turnWith();
  });
  final _time = ValueNotifier(0.0);

  Prefs get _prefs => context.library.prefs;
  Film? get _film => Film.byId(_prefs.film);
  bool get _rolling => _c?.value.isRecordingVideo ?? false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Lens.faces.addListener(_follow);
    if (Platform.isIOS) {
      _lay = _lie;
      Lens.screen.addListener(_turned);
    }
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// Opening and closing wait for each other, also between two visits: the plugin closes every camera at once.
  static Future<void> _line = Future.value();

  Future<void> _start() {
    final turn = ++_opening;
    setState(() => _trouble = null);
    return _line = _line.then((_) async {
      // A finger running through modes and lenses: open only what it settles on. Cameras of older phones choke on more.
      if (turn > 1) await Future.delayed(const Duration(milliseconds: 220));
      if (mounted && turn == _opening) await _open(turn);
    });
  }

  /// A camera that will not close must not keep every later one waiting.
  static Future<void> _close(CameraController c) => c.dispose().timeout(const Duration(seconds: 10)).catchError((Object e) => debugPrint('close: $e'));

  Future<void> _open(int turn) async {
    try {
      if (_cams.isEmpty) {
        _cams = await availableCameras();
        // Phones do not promise an order; open on the back lens.
        _which = math.max(0, _cams.indexWhere((x) => x.lensDirection == CameraLensDirection.back));
      }
      if (_cams.isEmpty) throw CameraException('none', 'none');
      // Photos want every pixel of the sensor, films a size that every phone can record. Only films ask for the microphone.
      CameraController make(bool audio) => CameraController(_cams[_which % _cams.length], _mode == Shot.photo ? ResolutionPreset.max : ResolutionPreset.veryHigh, enableAudio: audio);
      var c = make(!_silent && _mode == Shot.video);
      try {
        await c.initialize();
      } on CameraException catch (e) {
        await c.dispose();
        // No microphone permission: keep filming, just without sound.
        if (!e.code.startsWith('Audio')) rethrow;
        _silent = true;
        c = make(false);
        await c.initialize();
        if (mounted) say(context, 'Video sẽ không có tiếng vì chưa có quyền micro');
      }
      if (!mounted || turn != _opening) {
        await c.dispose();
        return;
      }
      final List<double> z;
      try {
        z = await Future.wait([c.getMinZoomLevel(), c.getMaxZoomLevel(), c.getMinExposureOffset(), c.getMaxExposureOffset()]);
      } catch (_) {
        await c.dispose();
        rethrow;
      }
      await c.setFlashMode(_flash).catchError((_) {});
      if (_zoom != 1) await c.setZoomLevel(_zoom.clamp(z[0], math.max(z[0], math.min(z[1], 12)))).catchError((_) {});
      if (!mounted || turn != _opening) {
        await c.dispose();
        return;
      }
      setState(() {
        _c = c;
        _minZoom = z[0];
        _maxZoom = math.min(z[1], 12);
        _zoom = _zoom.clamp(_minZoom, _maxZoom);
        _minEv = z[2];
        _maxEv = z[3];
        _ev = 0;
        _focus = _meter = null;
        _locked = false;
      });
      if (_prefs.geotag) _spot = Phone.where(); // Only now: Android answers one question about permissions at a time.
      await _meet(c, turn);
    } on CameraException catch (e) {
      if (!mounted || turn != _opening) return;
      setState(() {
        _denied = e.code.contains('Denied') || e.code.contains('Restricted') || e.code.contains('permission');
        _trouble = _denied ? 'RetroReel chưa được phép dùng máy ảnh. Bật quyền trong Cài đặt của máy rồi thử lại.' : 'Không mở được máy ảnh trên máy này.';
      });
    } catch (e) {
      debugPrint('camera: $e');
      if (mounted && turn == _opening) setState(() => _trouble = 'Không mở được máy ảnh trên máy này.');
    }
  }

  Future<void> _meet(CameraController c, int turn) async {
    final id = c.description.name, r = await Lens.range(id);
    if (r != null) await Lens.manual(id); // What was set by hand last time outlives the session.
    if (!mounted || turn != _opening) return;
    setState(() {
      _range = r;
      _iso = _ns = null;
    });
    await _watch();
  }

  bool _turning = false;

  /// Which way is up for the picture. The screen cannot tell: it stands still while its rotation is locked.
  DeviceOrientation get _side => Tilt.I.side;

  int _lay = 0;

  /// The screen turned: the marks stay on what they were put on.
  void _turned() {
    if (!mounted) return;
    final n = (_lie - _lay) % 4;
    _lay = _lie;
    setState(() {
      _focus = markAfter(_focus, n);
      _meter = markAfter(_meter, n);
    });
  }

  /// Quarter turns of the screen itself.
  int get _lie => turnsFor(Lens.screen.value ?? DeviceOrientation.portraitUp);

  /// iOS turns the picture itself the way the phone is held, so [_upright] has to know which way that is.
  /// A recording keeps the way it began.
  void _turnWith() {
    final c = _c;
    if (c == null || _turning || _rolling || _starting || _busy || c.value.lockedCaptureOrientation == _side) return;
    _turning = true;
    Lens.hold(c, _side).whenComplete(() => _turning = false);
  }

  /// The finder on iOS: stands still on the screen while the picture inside it turns with the phone.
  Widget _upright(CameraController c) => ValueListenableBuilder(
      valueListenable: c,
      builder: (_, v, _) => RotatedBox(quarterTurns: (turnsFor(v.recordingOrientation ?? v.lockedCaptureOrientation ?? v.deviceOrientation) - _lie) % 4, child: c.buildPreview()));

  /// Faces are looked for only while taking photos: a recording needs that stream for itself.
  Future<void> _watch() async {
    final c = _c;
    if (c == null) return;
    final on = await Lens.look(c.description.name, _prefs.faces && _mode == Shot.photo, wide: c.value.aspectRatio > 1.55);
    if (mounted) setState(() => _eyes = on);
  }

  /// Focus and metering follow the largest face, unless a finger pointed somewhere a moment ago.
  void _follow() {
    final l = Lens.faces.value, c = _c;
    if (l.isEmpty || c == null || _locked || DateTime.now().difference(_touched).inSeconds < 5) return;
    final at = l.reduce((a, b) => a.width > b.width ? a : b).center;
    if (_faceAt != null && (at - _faceAt!).distance < .12) return;
    _faceAt = at;
    final p = Offset(at.dx.clamp(0, 1), at.dy.clamp(0, 1));
    c.setFocusPoint(p).then((_) => c.setExposurePoint(p)).catchError((_) {});
  }

  /// A dial sends faster than a camera listens: only the newest pair counts.
  Future<void> _byHand() async {
    if (_telling) {
      _tellAgain = true;
      return;
    }
    _telling = true;
    do {
      _tellAgain = false;
      final c = _c;
      if (c == null) break;
      await Lens.manual(c.description.name, iso: _iso, ns: _ns);
    } while (_tellAgain);
    _telling = false;
  }

  void _auto() {
    if (_iso == null) return;
    setState(() => _iso = _ns = null);
    _byHand();
  }

  static double _log(num v) => math.log(v) / math.ln2;
  static String _shutter(double ns) {
    final s = ns / 1e9;
    return s >= .4 ? '${dec(s)} s' : '1/${(1 / s).round()}';
  }

  Widget _exposure(CameraController c) {
    final r = _range;
    final names = ['Bù sáng', 'Độ ấm', if (r != null) ...['ISO', 'Tốc độ chụp']];
    void hand({int? iso, int? ns}) {
      _iso = iso ?? _iso ?? 200.clamp(r!.$1, r.$2);
      _ns = ns ?? _ns ?? 16666667.clamp(r!.$3, r.$4);
      _byHand();
    }

    // Longer than a second is a blur in the hand; the finder would stand still too.
    final longest = r == null ? 1 : math.min(r.$4, 1000000000), shortest = r == null ? 1 : math.max(r.$3, 125000);
    return Column(children: [
      Row(children: [
        Expanded(child: Chips<int>(items: [for (var i = 0; i < names.length; i++) i], value: _dial.clamp(0, names.length - 1), padding: const EdgeInsets.symmetric(horizontal: 24), label: (i) => names[i], onTap: (i) => setState(() => _dial = i))),
        if (_iso != null) RoundIcon(Icons.auto_mode_rounded, 'Về đo sáng tự động', _auto, on: true),
        RoundIcon(_locked ? Icons.lock_rounded : Icons.lock_open_rounded, 'Khóa nét và sáng', _lock, on: _locked),
        const SizedBox(width: 8),
      ]),
      switch (_dial) {
        0 => Ring(
            key: const ValueKey(0),
            label: 'Bù sáng',
            min: math.min(_minEv, -.01),
            max: math.max(_maxEv, .01),
            value: _ev,
            show: (v) => '${v > 0 ? '+' : ''}${dec(v)}',
            onChanged: (v) {
              _auto();
              _ev = v;
              c.setExposureOffset(v).catchError((_) => 0.0);
            },
            onEnd: () => setState(() {})),
        2 when r != null => Ring(
            key: const ValueKey(2),
            label: 'ISO',
            min: _log(r.$1),
            max: _log(r.$2),
            zero: _log(r.$1),
            value: _log(_iso ?? 200.clamp(r.$1, r.$2)),
            show: (v) => _iso == null ? 'Tự động' : '${math.pow(2, v).round()}',
            onChanged: (v) => hand(iso: math.pow(2, v).round().clamp(r.$1, r.$2)),
            onEnd: () => setState(() {})),
        3 when r != null => Ring(
            key: const ValueKey(3),
            label: 'Tốc độ chụp',
            min: _log(shortest),
            max: _log(longest),
            zero: _log(shortest),
            value: _log(_ns ?? 16666667),
            show: (v) => _iso == null ? 'Tự động' : _shutter(math.pow(2, v) + .0),
            onChanged: (v) => hand(ns: math.pow(2, v).round().clamp(r.$3, r.$4)),
            onEnd: () => setState(() {})),
        _ => Ring(key: const ValueKey(1), label: 'Độ ấm', value: _wb, onChanged: (v) => _wb = v, onEnd: () => setState(() {})),
      },
    ]);
  }

  /// A recording that is just starting can be neither stopped nor abandoned.
  Future<void> _started() async {
    while (_starting) {
      await Future.delayed(const Duration(milliseconds: 30));
    }
  }

  /// The phone says "hidden" and "paused" one after the other; both get the same goodbye.
  Future<void> _stop() => _closing ??= _shut().whenComplete(() => _closing = null);

  Future<void> _shut() async {
    await _started();
    if (_rolling || _cutting != null) await _cut(); // A call or a home swipe must not cost the footage.
    for (var i = 0; _snapping && i < 100; i++) {
      await Future.delayed(const Duration(milliseconds: 30)); // Nor the picture being taken.
    }
    _opening++;
    _limit?.cancel();
    _since = null;
    final c = _c;
    if (mounted) setState(() => _c = null);
    if (c != null && _eyes) await Lens.look(c.description.name, false);
    _faceAt = null;
    if (c != null) await (_line = _line.then((_) => _close(c)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // iOS takes the encoder away from an app that is behind: the footage has to be closed while the app is still sliding away.
    if (Platform.isIOS && s == AppLifecycleState.inactive && (_rolling || _starting)) _started().then((_) => _cut()).ignore();
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _away = true;
      _stop().then((_) {
        // Back already, while the footage was being put away.
        if (mounted && _c == null && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _start();
      });
    } else if (s == AppLifecycleState.resumed && (_away || _reopen)) {
      // A question about permissions also ends in "resumed", without having been away. Starting again then would ask again, forever.
      _away = _reopen = false;
      if (_c == null) _start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _limit?.cancel();
    _opening++;
    Lens.faces.removeListener(_follow);
    Lens.screen.removeListener(_turned);
    if (_c case final c?) _line = _line.then((_) => Lens.look(c.description.name, false)).then((_) => _close(c));
    _ticker.dispose();
    _time.dispose();
    _shader.dispose();
    super.dispose();
  }

  Edit get _edit {
    final e = Edit(film: _film?.id);
    return _wb == 0 ? e : e.set(Tool.temp, _wb);
  }

  /// Asked for when the camera opened, so the shot does not wait for satellites.
  Future<(double, double)?> _place() async => _prefs.geotag ? await (_spot ??= Phone.where()).timeout(const Duration(seconds: 2), onTimeout: () => null) : null;

  /// The picture is safe first; the place follows when it is known.
  static Photo _locate(Photo p, Library lib, Future<(double, double)?> place) {
    place.then((at) => lib.locate(p.id, at)).ignore();
    return p;
  }

  Future<void> _shoot() async {
    if (_count > 0) return setState(() => _count = 0); // A second press calls the timer off.
    if (_c == null) return;
    if (_busy) {
      _more = _mode == Shot.photo && _timer == 0; // Pressed while the last shot is put away: taken right after it.
      return;
    }
    if (_mode == Shot.video && _rolling) return _cut();
    if (_mode == Shot.loop) return;
    if (_timer > 0) {
      final run = ++_countdown;
      for (var i = _timer; i > 0; i--) {
        if (!mounted || run != _countdown || (i < _timer && _count == 0)) return;
        setState(() => _count = i);
        Feel.tick();
        await Future.delayed(const Duration(seconds: 1));
      }
      if (!mounted || run != _countdown || _count == 0) return;
      setState(() => _count = 0);
    }
    if (_mode == Shot.video) return _roll();
    final c = _c, lib = context.library;
    if (c == null) return;
    _more = false;
    setState(() => _busy = true);
    try {
      final sealed = _prefs.sealed, place = _place();
      await Lens.hold(c, _side);
      _snapping = true;
      // A camera in trouble may never answer. Then it is closed and opened again, rather than the button staying dead.
      final f = await c.takePicture().timeout(const Duration(seconds: 12)).whenComplete(() => _snapping = false);
      Feel.clunk();
      if (mounted) {
        setState(() => _blink = true);
        Future.delayed(const Duration(milliseconds: 90), () => mounted ? setState(() => _blink = false) : null);
      }
      final p = _locate(await lib.add(f.path, own: true, edit: _edit, sealed: sealed), lib, place);
      if (mounted) context.analytics.logCaptureCompleted('photo');
      File(f.path).delete().ignore();
      if (!mounted) return;
      setState(() => _last = sealed ? null : p);
      if (sealed && lib.latent.length >= Library.rollLength) {
        say(context, 'Hết cuộn. Về bàn soi để tráng.');
      }
    } catch (e) {
      debugPrint('shoot: $e');
      _more = false;
      if (e is TimeoutException && mounted) _stop().then((_) => mounted && !_away ? _start() : null).ignore();
      if (mounted) say(context, 'Chưa chụp được. Thử lại nhé.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (_more && mounted && !_away && !_leaving && (_wish ?? _mode) == Shot.photo) return _shoot();
  }

  Future<void> _roll() async {
    if (_c == null || _rolling || _busy || _starting) return;
    setState(() => _starting = true);
    _let = false;
    try {
      if (_flash == FlashMode.torch) await _c!.setFlashMode(FlashMode.torch);
      await Lens.hold(_c!, _side);
      await _c!.startVideoRecording();
      Feel.clunk();
      if (!mounted) return;
      setState(() => _since = Stopwatch()..start());
      _limit = Timer(_let ? Duration.zero : Duration(seconds: _mode == Shot.loop ? 3 : 60), _cut);
    } catch (e) {
      debugPrint('roll: $e');
      if (mounted) say(context, 'Chưa quay được');
    } finally {
      _starting = false;
      if (mounted) setState(() {});
    }
  }

  /// Everyone who wants the recording ended waits for the same ending.
  Future<void> _cut() async {
    if (_starting) {
      _let = true;
      return;
    }
    _limit?.cancel();
    await (_cutting ??= _wrap().whenComplete(() => _cutting = null));
  }

  Future<void> _wrap() async {
    final c = _c;
    if (c == null || !_rolling) return;
    final lib = context.library, loop = _mode == Shot.loop, place = _place();
    setState(() => _busy = true);
    var broken = false;
    try {
      // Encoders need a moment of footage before they will close a file.
      final had = _since?.elapsedMilliseconds ?? 0;
      if (had < 700) await Future.delayed(Duration(milliseconds: 700 - had));
      XFile f;
      try {
        f = await c.stopVideoRecording();
      } catch (e) {
        // A full phone, or a camera taken away: keep what was filmed until then.
        broken = true;
        final left = Lens.footage;
        if (left == null || !await File(left).exists() || await File(left).length() == 0) rethrow;
        debugPrint('cut short: $e');
        f = XFile(left);
      }
      Feel.clunk();
      if (mounted) setState(() => _since = null);
      final p = await lib.add(f.path, own: true, edit: _edit, clip: loop ? Cut(end: 60, bounce: true, volume: 0) : null).then((p) => _locate(p, lib, place));
      if (mounted) context.analytics.logCaptureCompleted('video');
      File(f.path).delete().ignore();
      if (mounted) setState(() => _last = p);
    } catch (e) {
      debugPrint('cut: $e');
      if (mounted) say(context, 'Đoạn vừa quay không lưu được');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _since = null;
          if (broken) _c = null; // It would go on saying that it records.
        });
        if (broken) {
          _line = _line.then((_) => _close(c));
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ? _start().ignore() : _reopen = true;
        }
      }
    }
  }

  Future<void> _aim(Offset p, {bool focus = true, bool meter = true}) async {
    final c = _c;
    if (c == null) return;
    setState(() {
      if (focus) _focus = p;
      if (meter) _meter = p;
    });
    if (Platform.isIOS) {
      var q = p; // As it would be on an upright screen.
      for (var i = 0; i < _lie; i++) {
        q = Offset(1 - q.dy, q.dx);
      }
      return Lens.aim(c.description.name, q, focus: focus, meter: meter, locked: _locked);
    }
    try {
      if (focus && c.value.focusPointSupported) await c.setFocusPoint(p);
      if (meter && c.value.exposurePointSupported) await c.setExposurePoint(p);
    } on CameraException catch (_) {}
  }

  Future<void> _lock() async {
    setState(() => _locked = !_locked);
    Feel.clunk();
    try {
      await _c?.setFocusMode(_locked ? FocusMode.locked : FocusMode.auto);
      // On iOS this would throw away what was set by hand, which does not move anyway.
      if (!Platform.isIOS || _iso == null) await _c?.setExposureMode(_locked ? ExposureMode.locked : ExposureMode.auto);
    } on CameraException catch (_) {}
  }

  Future<void> _light() async {
    const order = [FlashMode.off, FlashMode.auto, FlashMode.always, FlashMode.torch];
    final next = order[(order.indexOf(_flash) + 1) % 4];
    try {
      await _c?.setFlashMode(next);
      if (mounted) setState(() => _flash = next);
    } on CameraException catch (_) {
      if (mounted) say(context, 'Ống kính này không có đèn');
    }
  }

  Widget _finder(CameraController c) {
    final film = _film, on = ui.ImageFilter.isShaderFilterSupported;
    Widget view = Platform.isIOS ? _upright(c) : CameraPreview(c);
    if (on) {
      view = AnimatedBuilder(
          animation: _time,
          child: view,
          builder: (_, child) {
            // Size and image are filled in by the engine; ours start after them.
            final e = _edit;
            Uniforms(_shader)
              ..all(const [0, 0])
              ..film(film, warmth: (e.v(Tool.temp)).clamp(-1, 1))
              ..all([_time.value % 60, .02]);
            return ImageFiltered(imageFilter: ui.ImageFilter.shader(_shader), child: child);
          });
    } else if (film != null && film.isMono) {
      view = ColorFiltered(colorFilter: const ColorFilter.matrix([.3, .59, .11, 0, 0, .3, .59, .11, 0, 0, .3, .59, .11, 0, 0, 0, 0, 0, 1, 0]), child: view);
    }
    return AspectRatio(
        aspectRatio: _lie.isOdd ? c.value.aspectRatio : 1 / c.value.aspectRatio,
        child: LayoutBuilder(builder: (_, b) {
          final s = b.biggest;
          Offset unit(Offset p) => Offset((p.dx / s.width).clamp(0, 1), (p.dy / s.height).clamp(0, 1));
          return GestureDetector(
              onTapDown: (_) => _touched = DateTime.now(),
              onTapUp: (d) => _prefs.bigShutter && _mode != Shot.loop ? _shoot() : _aim(unit(d.localPosition)),
              onLongPressStart: (d) => _aim(unit(d.localPosition)),
              onScaleStart: (_) => _zoomFrom = _zoom,
              onScaleUpdate: (d) {
                if (d.pointerCount < 2) return;
                _setZoom(_zoomFrom * d.scale);
              },
              child: Stack(clipBehavior: Clip.hardEdge, children: [
                Positioned.fill(child: RepaintBoundary(child: view)),
                Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _GridPainter(_grid)))),
                if (_eyes) Positioned.fill(child: IgnorePointer(child: ValueListenableBuilder(valueListenable: Lens.faces, builder: (_, l, _) => Semantics(label: l.isEmpty ? null : tr('Thấy ${l.length} khuôn mặt'), child: CustomPaint(painter: _Faces(l)))))),
                if (_focus case final f?) Positioned(left: f.dx * s.width - 32, top: f.dy * s.height - 32, child: IgnorePointer(child: _Reticle(key: ValueKey(f), locked: _locked))),
                if (_meter case final p?)
                  Positioned(
                      left: p.dx * s.width - 28,
                      top: p.dy * s.height - 28,
                      child: Semantics(
                          label: tr('Điểm đo sáng, kéo để tách khỏi điểm nét'),
                          child: GestureDetector(
                              onPanUpdate: (d) => setState(() => _meter = Offset((_meter!.dx + d.delta.dx / s.width).clamp(0, 1), (_meter!.dy + d.delta.dy / s.height).clamp(0, 1))),
                              onPanEnd: (_) => _aim(_meter!, focus: false),
                              child: Container(
                                  width: 56,
                                  height: 56,
                                  color: Colors.transparent,
                                  child: Center(child: Container(width: 30, height: 30, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.6)), child: const Icon(Icons.wb_sunny_outlined, size: 15, color: Colors.white))))))),
                if (_count > 0) Center(child: Text('$_count', style: T.display.copyWith(fontSize: 150, color: Colors.white))),
                Positioned.fill(child: IgnorePointer(child: AnimatedContainer(duration: Duration(milliseconds: _blink ? 20 : 160), color: _blink ? Colors.black : const Color(0x00000000)))),
              ]));
        }));
  }

  void _setZoom(double z) {
    z = z.clamp(_minZoom, _maxZoom);
    setState(() => _zoom = z);
    _c?.setZoomLevel(z).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.library, c = _c, film = _film, sealed = _prefs.sealed && _mode == Shot.photo;
    final steps = [for (final z in const [.5, 1.0, 2.0, 5.0]) if (z >= _minZoom - .05 && z <= _maxZoom + .01) z];
    return booth(PopScope(
        canPop: _since == null && !_busy && !_starting,
        onPopInvokedWithResult: (done, _) async {
          if (done || _leaving) return;
          _leaving = true;
          await _started();
          await _cut();
          // A shot still being put away: the door opens as soon as it is.
          while (_busy && mounted) {
            await Future.delayed(const Duration(milliseconds: 60));
          }
          _leaving = false;
          if (context.mounted) closeRoom(context);
        },
        child: Builder(
        builder: (context) => Scaffold(
            body: SafeArea(
                child: Column(children: [
              SizedBox(
                  height: 56,
                  child: Row(children: [
                    const SizedBox(width: 6),
                    RoundIcon(Icons.close_rounded, 'Đóng máy ảnh', () => Navigator.maybePop(context)),
                    const Spacer(),
                    if (_since == null) ...[
                      RoundIcon(switch (_flash) { FlashMode.off => Icons.flash_off_rounded, FlashMode.auto => Icons.flash_auto_rounded, FlashMode.always => Icons.flash_on_rounded, FlashMode.torch => Icons.highlight_rounded },
                          'Đèn: ${switch (_flash) { FlashMode.off => 'tắt', FlashMode.auto => 'tự động', FlashMode.always => 'bật', FlashMode.torch => 'sáng liên tục' }}', _light, on: _flash != FlashMode.off),
                      if (_mode != Shot.loop) RoundIcon(switch (_timer) { 3 => Icons.timer_3_rounded, 10 => Icons.timer_10_rounded, _ => Icons.timer_off_outlined }, 'Hẹn giờ: ${_timer == 0 ? 'tắt' : '$_timer giây'}', () => setState(() => _timer = const {0: 3, 3: 10, 10: 0}[_timer]!), on: _timer > 0),
                      RoundIcon(switch (_grid) { 1 => Icons.grid_3x3_rounded, 2 => Icons.crop_square_rounded, _ => Icons.grid_off_rounded }, 'Đường lưới', () => setState(() => _grid = (_grid + 1) % 3)),
                      RoundIcon(Icons.exposure_rounded, 'Bù sáng, ISO, tốc độ, khóa nét', () => setState(() => _dials = !_dials), on: _dials),
                      RoundIcon(sealed ? Icons.lock_clock_rounded : Icons.lock_open_rounded, 'Cuộn niêm phong', () {
                        _prefs.sealed = !_prefs.sealed;
                        lib.touch();
                        setState(() {});
                        say(context, _prefs.sealed ? 'Cuộn niêm phong: chụp ${Library.rollLength} kiểu, tráng xong mới được xem.' : 'Đã mở niêm phong. Ảnh hiện ra ngay.');
                      }, on: _prefs.sealed),
                    ] else
                      StreamBuilder(stream: Stream.periodic(const Duration(milliseconds: 100)), builder: (_, _) => Text(dec((_since?.elapsedMilliseconds ?? 0) / 1000), style: T.dial.copyWith(color: C.red))),
                    const SizedBox(width: 10),
                  ])),
              Expanded(
                  child: Center(
                      child: _trouble != null
                          ? Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_trouble!, textAlign: TextAlign.center, style: T.body), const SizedBox(height: 18), if (_denied) ...[FilledButton(onPressed: Phone.settings, child: const Text('Mở Cài đặt')), const SizedBox(height: 10), OutlinedButton(onPressed: _start, child: const Text('Thử lại'))] else FilledButton(onPressed: _start, child: const Text('Thử lại'))]))
                          : c == null
                              ? const CircularProgressIndicator()
                              : _finder(c))),
              if (_dials && c != null) _exposure(c),
              if (steps.length > 1 && _since == null)
                SizedBox(
                    height: 44,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (final z in steps)
                        Press(
                            label: 'Phóng ${dec(z, z < 1 ? 1 : 0)} lần',
                            onTap: () => _setZoom(z),
                            child: SizedBox(width: 52, height: 44, child: Center(child: Text('${dec(z, z < 1 ? 1 : 0)}×', style: T.label.copyWith(fontSize: 15, color: (_zoom - z).abs() < .15 ? C.red : context.soft))))),
                    ])),
              Chips<Shot>(items: Shot.values, value: _mode, label: (s) => s.label, padding: const EdgeInsets.symmetric(horizontal: 24), onTap: _turnTo),
              SizedBox(
                  height: 128,
                  child: Row(children: [
                    Expanded(
                        child: Center(
                            child: sealed
                                ? Column(mainAxisSize: MainAxisSize.min, children: [Text('${lib.latent.length}/${Library.rollLength}', style: T.dial), const Text('đã chụp', style: T.label)])
                                : _last == null
                                    ? const SizedBox()
                                    : Press(
                                        label: 'Xem tấm vừa chụp',
                                        onTap: () {
                                          final p = lib.byId(_last!.id);
                                          if (p != null) Navigator.push(context, Lift(Viewer(ids: [for (final x in lib.photos) x.id], start: p.id)));
                                        },
                                        child: TweenAnimationBuilder(
                                            key: ValueKey(_last!.id),
                                            tween: Tween(begin: 0.0, end: 1.0),
                                            duration: const Duration(milliseconds: 520),
                                            curve: Curves.easeOutBack,
                                            builder: (_, t, child) => Transform.rotate(angle: -.09 * t, child: Transform.scale(scale: .4 + .6 * t, child: child)),
                                            child: Container(width: 58, height: 72, padding: const EdgeInsets.all(3), color: C.paper, child: lib.byId(_last!.id) == null ? null : thumbOf(lib.thumb(lib.byId(_last!.id)!))))))),
                    _Shutter(mode: _mode, rolling: _since != null, busy: _busy, onTap: _shoot, onHold: _mode == Shot.loop ? _roll : null, onRelease: _mode == Shot.loop ? _cut : null),
                    Expanded(
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Press(
                          label: 'Phim đang lắp: ${film?.name ?? 'không phim'}. Chạm để đổi',
                          onTap: _load,
                          child: SizedBox(width: 72, height: 104, child: film == null ? const Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text('Mộc', style: T.title))) : OverflowBox(maxWidth: 124, maxHeight: 124, child: Canister(film, yaw: -.2, pull: 0)))),
                      if (_cams.length > 1)
                        RoundIcon(Icons.cameraswitch_outlined, 'Đổi máy trước, sau', _rolling || _busy || _starting
                            ? null
                            : () async {
                                final now = _cams[_which % _cams.length].lensDirection;
                                final i = _cams.indexWhere((x) => x.lensDirection != now);
                                _which = i < 0 ? _which + 1 : i;
                                await _stop();
                                if (mounted) await _start();
                              }),
                    ])),
                  ])),
            ]))))));
  }

  Shot? _wish;

  /// Pressed while the last shot is still being put away: done as soon as it is, not forgotten.
  Future<void> _turnTo(Shot s) async {
    if (_rolling || _starting || _count > 0) return;
    _wish = s;
    while (mounted && _busy) {
      await Future.delayed(const Duration(milliseconds: 40));
    }
    if (!mounted || _wish != s || s == _mode || _rolling || _starting || _count > 0) return;
    setState(() => _mode = s);
    await _stop();
    if (mounted) await _start();
  }

  /// Change film without leaving the camera.
  Future<void> _load() async {
    final lib = context.library;
    await sheet(
        context,
        (c) => StatefulBuilder(builder: (c, set) {
              final all = orderedFilms(lib.prefs), f = _film;
              // The loaded film is on the rack even when its family was put out of sight.
              final list = <Film?>[null, if (f != null && !all.any((x) => x.id == f.base)) Film.byId(f.base), ...all];
              void load(Film? x) {
                lib.prefs.film = x?.id ?? '';
                lib.touch();
                set(() {});
                setState(() {});
              }

              return Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                    height: 210,
                    child: FilmRack(
                        films: list,
                        selected: f?.base,
                        fraction: .4,
                        pull: .4,
                        onSelect: (x) => load(x?.dip(_film?.soak ?? Soak.normal)),
                        onTapSelected: () => closeRoom(c))),
                Text(f?.name ?? 'Không phim', style: T.title),
                if (f != null) Chips<Soak>(items: Soak.values, value: f.soak, padding: const EdgeInsets.symmetric(horizontal: 24), label: (s) => s.label, onTap: (s) => load(f.dip(s))),
                Padding(padding: const EdgeInsetsDirectional.fromSTEB(32, 6, 32, 24), child: Text(f?.note ?? 'Đúng như mắt máy nhìn thấy.', textAlign: TextAlign.center, style: T.body)),
              ]);
            }));
  }
}

/// Quarter turns that stand a picture made upright for [side] upright on a screen that never turns.
int turnsFor(DeviceOrientation side) => switch (side) { DeviceOrientation.portraitUp => 0, DeviceOrientation.landscapeLeft => 1, DeviceOrientation.portraitDown => 2, DeviceOrientation.landscapeRight => 3 };

class _Shutter extends StatelessWidget {
  const _Shutter({required this.mode, required this.rolling, required this.busy, required this.onTap, this.onHold, this.onRelease});
  final Shot mode;
  final bool rolling, busy;
  final VoidCallback onTap;
  final VoidCallback? onHold, onRelease;
  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      label: tr(switch (mode) { Shot.photo => 'Chụp', Shot.video => rolling ? 'Dừng quay' : 'Quay', Shot.loop => 'Nhấn giữ để quay vòng lặp' }),
      onTap: onHold == null ? onTap : (rolling ? onRelease : onHold),
      child: GestureDetector(
          onTap: onHold == null ? onTap : null,
          onLongPressStart: onHold == null ? null : (_) => onHold!(),
          onLongPressEnd: onRelease == null ? null : (_) => onRelease!(),
          child: AnimatedScale(
              scale: busy ? .92 : 1,
              duration: const Duration(milliseconds: 90),
              child: Container(
                  width: 88,
                  height: 88,
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: [Color(0xFF6E6B68), Color(0xFFF1EDE6), Color(0xFF55524F), Color(0xFFD8D3CB), Color(0xFF6E6B68)])),
                  padding: const EdgeInsets.all(6),
                  child: DecoratedBox(
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: C.booth),
                      child: Center(
                          child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              width: rolling ? 32 : 66,
                              height: rolling ? 32 : 66,
                              decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(rolling ? 8 : 33),
                                  gradient: RadialGradient(center: const Alignment(-.35, -.45), colors: mode == Shot.photo ? const [Color(0xFFFFFFFF), Color(0xFFCFC8BE)] : const [Color(0xFFFF7A61), Color(0xFFE0230C)])),
                              child: mode == Shot.loop && !rolling ? const Icon(Icons.all_inclusive_rounded, color: C.dark, size: 28) : null)))))));
}

class _Reticle extends StatelessWidget {
  const _Reticle({super.key, required this.locked});
  final bool locked;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
      tween: Tween(begin: 1.5, end: 1.0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (_, s, c) => Transform.scale(scale: s, child: c),
      child: Container(width: 64, height: 64, decoration: BoxDecoration(border: Border.all(color: locked ? const Color(0xFFFFC23D) : C.red, width: 1.8), borderRadius: BorderRadius.circular(6))));
}

class _Faces extends CustomPainter {
  _Faces(this.faces);
  final List<Rect> faces;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = const Color(0xE6FFC23D)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    for (final f in faces) {
      final r = Rect.fromLTRB(f.left * s.width, f.top * s.height, f.right * s.width, f.bottom * s.height), k = r.width * .22;
      for (final (o, x, y) in [(r.topLeft, 1, 1), (r.topRight, -1, 1), (r.bottomLeft, 1, -1), (r.bottomRight, -1, -1)]) {
        c.drawPath(
            Path()
              ..moveTo(o.dx, o.dy + k * y)
              ..quadraticBezierTo(o.dx, o.dy, o.dx + k * x, o.dy),
            p);
      }
    }
  }

  @override
  bool shouldRepaint(_Faces o) => o.faces != faces;
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.mode);
  final int mode;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..color = const Color(0x55FFFFFF)..strokeWidth = .8;
    if (mode == 1) {
      for (var i = 1; i < 3; i++) {
        c.drawLine(Offset(s.width * i / 3, 0), Offset(s.width * i / 3, s.height), p);
        c.drawLine(Offset(0, s.height * i / 3), Offset(s.width, s.height * i / 3), p);
      }
    }
    if (mode == 2) {
      final r = Rect.fromCenter(center: s.center(Offset.zero), width: s.shortestSide, height: s.shortestSide);
      final d = Paint()..color = const Color(0x77000000);
      c.drawRect(Rect.fromLTRB(0, 0, s.width, r.top), d);
      c.drawRect(Rect.fromLTRB(0, r.bottom, s.width, s.height), d);
      c.drawRect(r, p..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(_GridPainter o) => o.mode != mode;
}
