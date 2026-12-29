import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../data/phone.dart';
import '../domain/board.dart';
import '../domain/clip.dart';
import '../domain/edit.dart';
import 'lab.dart';

class Probe {
  const Probe(this.size, this.seconds, this.fps, this.sound);
  final Size size;
  final double seconds, fps;
  final bool sound;
}

/// The thin line to the phone's codecs. Everything creative stays on this side of it.
abstract class Codecs {
  static Codecs I = PhoneCodecs();
  Future<Probe> probe(String path);
  Future<int> open(String path, int side);
  Future<ui.Image> frame(int id, double seconds);
  Future<void> close(int id);
  Future<int> pcm(String path, String out, double from, double to);
  /// [at] and [place] are written into the film: when and where it was taken.
  Future<int> encode(String path, int w, int h, int fps, {String? pcm, DateTime? at, (double, double)? place});
  Future<void> push(int id, Uint8List rgba);
  Future<void> finish(int id);
  Future<void> cancel(int id);
}

class PhoneCodecs implements Codecs {
  static const _c = MethodChannel('hien/reel');
  @override
  Future<Probe> probe(String path) async {
    final m = (await _c.invokeMapMethod<String, Object?>('probe', {'path': path}))!;
    double n(String k) => (m[k] as num).toDouble();
    return Probe(Size(n('w'), n('h')), n('seconds'), n('fps').clamp(1, 240), m['sound'] == true);
  }

  @override
  Future<int> open(String path, int side) async => (await _c.invokeMethod<int>('open', {'path': path, 'side': side}))!;
  @override
  Future<ui.Image> frame(int id, double s) async {
    final m = await _c.invokeMapMethod<String, Object?>('frame', {'id': id, 'us': (s * 1e6).round()});
    if (m == null) throw StateError('Đã đóng video');
    return imageOf(m['rgba'] as Uint8List, m['w'] as int, m['h'] as int);
  }

  static Future<ui.Image> imageOf(Uint8List rgba, int w, int h) {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }

  @override
  Future<void> close(int id) => _c.invokeMethod('close', {'id': id});
  @override
  Future<int> pcm(String path, String out, double from, double to) async =>
      (await _c.invokeMethod<int>('pcm', {'path': path, 'out': out, 'from': (from * 1e6).round(), 'to': (to * 1e6).round()}))!;
  @override
  Future<int> encode(String path, int w, int h, int fps, {String? pcm, DateTime? at, (double, double)? place}) async =>
      (await _c.invokeMethod<int>('encode', {'path': path, 'w': w, 'h': h, 'fps': fps, 'rate': (w * h * fps * .16).round().clamp(1500000, 40000000), 'pcm': pcm, 'at': at?.millisecondsSinceEpoch, 'place': place == null ? null : [place.$1, place.$2]}))!;
  @override
  Future<void> push(int id, Uint8List rgba) => _c.invokeMethod('push', {'id': id, 'rgba': rgba});
  @override
  Future<void> finish(int id) => _c.invokeMethod('finish', {'id': id});
  @override
  Future<void> cancel(int id) => _c.invokeMethod('cancel', {'id': id});
}

/// One developed picture stream: a still, or a video read at the pace its clip asks for.
class Strip {
  Strip(this.path, this.media, {required this.side});
  final String path;
  Media media;
  final int side;
  Plate? _plate;
  ui.Image? _mask;
  List<Stroke> _masked = const [];
  int? _id;

  /// The two source frames slow motion is currently melting together, by frame number.
  final _pair = <int, ui.Image>{};
  double _at = -1;
  double fps = 30;
  Future<void> _busy = Future.value();
  bool _closed = false;

  Plate? get plate => _plate;
  ui.Image? get mask => _mask;

  Future<void> _load(double t) async {
    if (_closed) return;
    await _paintMask();
    final clip = media.clip;
    if (clip == null) {
      _plate ??= await Lab.I.open(path, longSide: side);
    } else {
      final at = clip.sourceAt(t);
      if (_plate != null && (at - _at).abs() < 1e-4) return;
      if (_id == null) {
        fps = (await Codecs.I.probe(path)).fps;
        _id = await Codecs.I.open(path, side);
      }
      ui.Image im;
      // Slow footage: melt neighbouring frames together instead of repeating them.
      final slow = clip.smooth && clip.slowest < 1;
      if (slow) {
        final k = at * fps, n = k.floor(), f = k - n;
        final alone = f < .04 || (n + 1) / fps > clip.length;
        _pair.removeWhere((i, im) {
          final old = i != n && i != n + 1;
          if (old) im.dispose();
          return old;
        });
        // Going forward ask in order, going backward in reverse, so the decoder never has to turn round.
        for (final i in alone ? [n] : (clip.reverse ? [n + 1, n] : [n, n + 1])) {
          _pair[i] ??= await Codecs.I.frame(_id!, (i + .1) / fps);
        }
        final first = _pair[n]!;
        if (alone) {
          im = first.clone();
        } else {
          final second = _pair[n + 1]!;
          final r = ui.PictureRecorder();
          Canvas(r)
            ..drawImage(first, Offset.zero, Paint())
            ..drawImage(second, Offset.zero, Paint()..color = Color.fromRGBO(0, 0, 0, f));
          final p = r.endRecording();
          im = await p.toImage(first.width, first.height);
          p.dispose();
        }
      } else {
        im = await Codecs.I.frame(_id!, at);
      }
      final next = await Lab.I.fromImage(im);
      if (_closed) return next.dispose();
      _plate?.dispose();
      _plate = next;
      _at = at;
    }
    await _paintMask();
  }

  /// The layer may come back from the darkroom with other strokes, or none.
  Future<void> _paintMask() async {
    final want = media.edit.strokes;
    if (_plate == null || identical(want, _masked) || (want.isEmpty && _mask == null)) return;
    final next = want.isEmpty ? null : await Lab.I.mask(want, _plate!.size);
    if (_closed) return next?.dispose();
    _mask?.dispose();
    _mask = next;
    _masked = want;
  }

  /// Loads the frame for output second [t]. Calls queue up; a closed strip ignores them.
  Future<void> seek(double t) => _busy = _busy.catchError((_) {}).then((_) => _load(t));

  Future<void> close() async {
    _closed = true;
    await _busy.catchError((_) {});
    _plate?.dispose();
    _mask?.dispose();
    _plate = null;
    _mask = null;
    for (final im in _pair.values) {
      im.dispose();
    }
    _pair.clear();
    if (_id case final id?) await Codecs.I.close(id);
    _id = null;
  }
}

/// Draws boards. The preview and the export call exactly the same code.
class Projector {
  Projector(this.pathOf, {required this.side, this.ratio = 1});
  final String Function(String file) pathOf;
  final int side;

  /// Shape of the board: [side] is the longer of its two.
  double ratio;
  final _strips = <int, Strip>{};
  final _shaders = <int, ui.FragmentShader>{};
  bool _closed = false;

  @visibleForTesting
  Size? sizeOf(int layer) => _strips[layer]?.plate?.size;

  @visibleForTesting
  ui.Image? maskOf(int layer) => _strips[layer]?.mask;

  /// True when every picture of [s] can be drawn.
  bool holds(Scene s) => s.layers.every((l) => l.media == null || (_strips[l.id]?.plate != null && _strips[l.id]!.media.source == l.media!.source));

  Strip _strip(Layer l, Media m) => Strip(pathOf(m.source), m, side: sideFor(l, m));

  /// How large a source has to be opened to fill its box without being blown up:
  /// the picture covers the box, and what is cut away does not count.
  @visibleForTesting
  int sideFor(Layer l, Media m) {
    final unit = side * math.min(1, ratio), a = m.aspect, w = math.max(l.w * unit, l.h * unit * a);
    final kept = math.max(m.edit.crop.width, m.edit.crop.height).clamp(.25, 1.0);
    return (math.max(w, w / a) / kept).round().clamp(64, m.clip == null ? 4096 : math.max(side, 2560));
  }

  static double _local(Media m, double t) => m.clip == null ? 0 : math.min(t, m.clip!.duration - .001);

  /// A layer grew or was cut closer: a sharper strip takes over once it has something to show.
  Future<void> _enlarge(Layer l, Media m, double t) async {
    final old = _strips[l.id], big = _strip(l, m);
    try {
      await big.seek(_local(m, t));
    } catch (_) {
      big.close().ignore();
      rethrow;
    }
    if (_closed || !identical(_strips[l.id], old)) return big.close();
    _strips[l.id] = big;
    old!.close().ignore();
  }

  /// Loads [s] at second [t]. [keep] is still on screen; [next] follows and is opened ahead of its turn.
  Future<void> ready(Scene s, double t, {Scene? keep, Scene? next}) async {
    final want = {for (final x in [s, ?keep, ?next]) for (final l in x.layers) if (l.media != null) l.id};
    for (final id in _strips.keys.where((k) => !want.contains(k)).toList()) {
      unawaited(_strips.remove(id)!.close());
      _shaders.remove(id)?.dispose(); // It holds on to the picture it drew last.
    }
    await Future.wait([
      for (final l in s.layers)
        if (l.media case final m?)
          () {
            var st = _strips[l.id];
            if (st == null || st.media.source != m.source) {
              if (st != null) unawaited(st.close());
              st = _strips[l.id] = _strip(l, m);
            } else if (sideFor(l, m) > st.side * 1.3) {
              return _enlarge(l, m, t);
            }
            st.media = m;
            // Shorter clips hold their last frame while the scene runs on.
            return st.seek(_local(m, t));
          }(),
    ]);
    if (next == null || _closed) return;
    for (final l in next.layers) {
      if (l.media case final m? when !_strips.containsKey(l.id)) (_strips[l.id] = _strip(l, m)).seek(0).ignore();
    }
  }

  /// Sizes are rounded to whole dots; with the board's own [ratio] a full picture still reaches every edge.
  void paint(Canvas c, Size s, Scene scene, {double time = 0, int? skip, double? ratio}) {
    final tall = ratio == null ? s.width : s.height * ratio;
    c.save();
    c.clipRect(Offset.zero & s);
    c.drawRect(Offset.zero & s, Paint()..color = Color(scene.color));
    for (final l in scene.layers) {
      if (l.id == skip) continue;
      final box = Rect.fromCenter(center: Offset.zero, width: l.w * s.width, height: l.h * tall);
      final layered = l.opacity < 1 || l.blend != 0;
      if (layered) {
        c.saveLayer(Offset.zero & s, Paint()..color = Color.fromRGBO(0, 0, 0, l.opacity)..blendMode = blends[l.blend].$2);
      }
      c.save();
      c.translate(l.pos.dx * s.width, l.pos.dy * s.height);
      c.rotate(l.angle);
      c.scale(l.flipX ? -1 : 1, l.flipY ? -1 : 1);
      final p = Paint()..color = Color(l.color);
      switch (l.kind) {
        case LayerKind.rect:
          c.drawRect(box, p);
        case LayerKind.oval:
          c.drawOval(box, p);
        case LayerKind.triangle:
          c.drawPath(Path()..addPolygon([box.topCenter, box.bottomRight, box.bottomLeft], true), p);
        case LayerKind.text:
          final tp = Finish.text(l.text, l.h * s.width * .5, Color(l.color), font: l.font, max: box.width);
          tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
        case LayerKind.media:
          final st = _strips[l.id];
          final pl = st?.plate;
          if (pl == null) {
            c.drawRect(box, Paint()..color = const Color(0x22000000));
          } else {
            c.clipRect(box);
            final e = l.media!.edit, out = Finish.outer(e.content(pl.size), e.frame);
            final k = math.max(box.width / out.width, box.height / out.height);
            final o = out * k;
            c.translate(-o.width / 2, -o.height / 2);
            Finish.paint(c, o, pl, e, _shaders.putIfAbsent(l.id, Lab.I.newShader), mask: st!.mask, time: l.media!.isVideo ? time : 0, date: l.media!.at);
          }
      }
      c.restore();
      if (layered) c.restore();
    }
    c.restore();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await Future.wait([for (final s in _strips.values) s.close()]);
    _strips.clear();
    for (final s in _shaders.values) {
      s.dispose();
    }
    _shaders.clear();
  }
}

/// A piece of sound placed on the output timeline.
class Cue {
  const Cue(this.path, this.clip, this.at, this.until, this.volume);
  final String path;
  final Cut clip;
  final double at, until, volume;
}

abstract final class Mixer {
  static const rate = 44100;

  /// Mixes interleaved stereo. Each cue comes with its decoded sound, from its clip's start.
  static Int16List mix(List<(Cut, double, double, double, Int16List)> cues, double seconds) =>
      _slice([for (final (c, a, u, v, p) in cues) (c, a, u, v, p.length ~/ 2, (int from, int n) => Int16List.sublistView(p, from * 2, (from + n) * 2))], 0, (seconds * rate).round());

  static const _hop = 64;

  /// Output samples [s0] up to [s1]. Only the stretch of source that is heard there gets read, so long videos fit in memory.
  static Int16List _slice(List<(Cut, double, double, double, int, Int16List Function(int from, int n))> cues, int s0, int s1) {
    final acc = Float32List((s1 - s0) * 2);
    for (final (clip, at, until, vol, frames, read) in cues) {
      final from = (at * rate).round(), to = (math.min(until, at + clip.duration) * rate).round();
      // Steps are counted from where the cue begins, so slices meet without a seam.
      final lo = from + (math.max(s0, from) - from) ~/ _hop * _hop, hi = math.min(s1, to);
      if (lo >= hi) continue;
      double src(int i) => (clip.sourceAt((i - from) / rate) - clip.start) * rate;
      var low = double.infinity, high = -1.0;
      for (var i = lo; i < hi + _hop; i += _hop) {
        final x = src(i);
        low = math.min(low, x);
        high = math.max(high, x);
      }
      final base = (low.floor() - 32).clamp(0, frames), top = (high.ceil() + 32).clamp(base, frames);
      final pcm = read(base, top - base), fade = math.min(220, (to - from) ~/ 2);
      for (var i = lo; i < hi; i += _hop) {
        final a = src(i), b = src(i + _hop);
        // Fast footage: average what is skipped, or it whistles.
        final span = math.max(1, ((b - a).abs() / _hop).round());
        for (var k = 0; k < _hop; k++) {
          final o = i + k;
          if (o < s0 || o >= hi) continue;
          final p = a + (b - a) * k / _hop, j = p.floor(), f = p - j;
          // Short fades hide the click where sound starts and stops.
          final g = math.min(1.0, math.min(o - from, to - 1 - o) / math.max(1, fade)) * vol;
          for (var ch = 0; ch < 2; ch++) {
            double v = 0;
            if (span > 1) {
              var q = 0;
              for (var z = 0; z < span; z++) {
                final jj = j + (b > a ? z : -z);
                if (jj >= base && jj < top) q += pcm[(jj - base) * 2 + ch];
              }
              v = q / span;
            } else if (j >= base && j + 1 < top) {
              v = pcm[(j - base) * 2 + ch] * (1 - f) + pcm[(j - base) * 2 + 2 + ch] * f;
            }
            acc[(o - s0) * 2 + ch] += v * g;
          }
        }
      }
    }
    final out = Int16List(acc.length);
    for (var i = 0; i < out.length; i++) {
      final v = acc[i] / 32768;
      // Gentle limiter above 0.9 so two loud layers do not crackle.
      final a = v.abs();
      final y = a < .9 ? v : v.sign * (.9 + .1 * (1 - math.exp(-(a - .9) * 10)));
      out[i] = (y * 32767).round().clamp(-32768, 32767);
    }
    return out;
  }

  /// Mixes files of decoded sound into the file [out], ten seconds at a time.
  static void mixFiles(List<(Cut, double, double, double, String)> cues, double seconds, String out) {
    final open = [for (final q in cues) File(q.$5).openSync()], to = File(out).openSync(mode: FileMode.write);
    try {
      final all = [
        for (final (i, (c, a, u, v, _)) in cues.indexed)
          (c, a, u, v, open[i].lengthSync() ~/ 4, (int from, int n) {
            open[i].setPositionSync(from * 4);
            final b = Uint8List(n * 4);
            open[i].readIntoSync(b);
            return b.buffer.asInt16List();
          }),
      ];
      final n = (seconds * rate).round();
      for (var s = 0; s < n; s += rate * 10) {
        final x = _slice(all, s, math.min(n, s + rate * 10));
        to.writeFromSync(x.buffer.asUint8List());
      }
    } finally {
      for (final f in [...open, to]) {
        f.closeSync();
      }
    }
  }

  static List<Cue> cuesOf(Board b, String Function(String) pathOf) => [
        for (var i = 0; i < b.scenes.length; i++)
          for (final l in b.scenes[i].layers)
            if (l.media?.clip case final c? when c.volume * b.volume > .001)
              Cue(pathOf(l.media!.source), c, b.startOf(i), b.startOf(i) + b.scenes[i].seconds, c.volume * b.volume),
      ];

  /// Returns a raw PCM file, or null when there is nothing to hear.
  static Future<File?> render(List<Cue> cues, double seconds, Directory dir) async {
    final got = <(Cut, double, double, double, String)>[];
    for (var i = 0; i < cues.length; i++) {
      final q = cues[i], f = '${dir.path}/cue_$i.pcm';
      for (var go = 0; go < 2; go++) {
        try {
          if (Platform.isIOS) await Phone.front();
          if (await Codecs.I.pcm(q.path, f, q.clip.start, q.clip.end) > 0) got.add((q.clip, q.at, q.until, q.volume, f));
          break;
        } on PlatformException catch (e) {
          // Taken away for a moment, or a kind of sound this phone cannot read: then the picture still comes out.
          debugPrint('sound of ${q.path}: ${e.message}');
        }
      }
    }
    if (got.isEmpty) return null;
    final out = '${dir.path}/mix.pcm';
    await Isolate.run(() => mixFiles(got, seconds, out));
    for (final q in got) {
      await File(q.$5).delete();
    }
    return File(out);
  }

  /// Puts the header of a WAV file in front of [pcm] without holding the sound in memory.
  static Future<File> wavFile(File pcm, String path) async {
    final out = File(path).openWrite()..add(_head(await pcm.length()));
    await out.addStream(pcm.openRead());
    await out.close();
    return File(path);
  }

  static Uint8List _head(int length) {
    final h = ByteData(44);
    void s(int o, String t) {
      for (var i = 0; i < 4; i++) {
        h.setUint8(o + i, t.codeUnitAt(i));
      }
    }

    s(0, 'RIFF');
    h.setUint32(4, 36 + length, Endian.little);
    s(8, 'WAVE');
    s(12, 'fmt ');
    h
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 2, Endian.little)
      ..setUint32(24, rate, Endian.little)
      ..setUint32(28, rate * 4, Endian.little)
      ..setUint16(32, 4, Endian.little)
      ..setUint16(34, 16, Endian.little);
    s(36, 'data');
    h.setUint32(40, length, Endian.little);
    return h.buffer.asUint8List();
  }
}

/// A single edited video is a one-layer film whose board has the picture's own shape.
Board boardOf(Media m) => Board(movie: true, ratio: m.aspect, scenes: [
      Scene(color: 0xFF000000, seconds: math.max(Scene.minSeconds, m.clip!.duration), layers: [Layer(1, LayerKind.media, media: m, w: 1, h: 1 / m.aspect)]),
    ]);

Size evenSize(double ratio, int side) {
  final w = ratio >= 1 ? side + .0 : side * ratio, h = ratio >= 1 ? side / ratio : side + .0;
  int e(double v) => math.max(2, (v / 2).round() * 2);
  return Size(e(w) + .0, e(h) + .0);
}

class Cutter {
  bool _stop = false;
  void cancel() => _stop = true;

  /// Renders [b] to an mp4. Returns null when cancelled.
  /// Android may take a codec away half way, for a call or a game; a film that was already being written is begun once more.
  /// iOS takes everything away from an app that is left, however often that happens: there each return begins it again.
  Future<File?> run(Board b, String Function(String) pathOf, File out, {int side = 1280, int fps = 30, DateTime? at, (double, double)? place, void Function(double)? onProgress}) async {
    var begun = false, again = false;
    Future<File?> once() => _run(b, pathOf, out, side: side, fps: fps, at: at, place: place, onProgress: (v) {
          begun = true;
          onProgress?.call(v);
        });
    final life = Platform.isIOS ? AppLifecycleListener(onHide: () => _leaves++) : null;
    try {
      while (true) {
        if (Platform.isIOS) await Phone.front();
        final leaves = _leaves;
        try {
          return await once();
        } catch (e) {
          if (_stop) return null;
          if (_leaves == leaves) {
            if (e is! PlatformException || !begun || again) rethrow;
            again = true;
          }
          debugPrint('film begun again: $e');
        }
      }
    } finally {
      life?.dispose();
    }
  }

  /// How often the app was left while it worked. Counted on iOS only.
  int _leaves = 0;

  Future<File?> _run(Board b, String Function(String) pathOf, File out, {required int side, required int fps, DateTime? at, (double, double)? place, required void Function(double) onProgress}) async {
    final dir = await Directory.systemTemp.createTemp('hien_cut');
    late Size size;
    late Projector pj;
    int? enc;
    var open = false;
    final last = math.max(1, (b.seconds * fps).round()) - 1;
    Future<void> load(int i) {
      final (k, local) = b.at(i / fps);
      return pj.ready(b.scenes[k], local)..ignore(); // Awaited, errors and all, when its turn comes.
    }

    var ahead = Future<void>.value(), sent = Future<void>.value();
    try {
      final sound = await Mixer.render(Mixer.cuesOf(b, pathOf), b.seconds, dir);
      if (_stop) return null;
      // Simple phones cannot write every shape at full size (a square of 1920, say): rather a smaller film than none.
      final sides = {side, math.min(side, 1280), math.min(side, 960)};
      for (final s in sides) {
        size = evenSize(b.ratio, s);
        try {
          enc = await Codecs.I.encode(out.path, size.width.toInt(), size.height.toInt(), fps, pcm: sound?.path, at: at, place: place);
          side = s;
          break;
        } on PlatformException catch (e) {
          debugPrint('encoder at $size: ${e.message}');
          if (s == sides.last) rethrow;
        }
      }
      pj = Projector(pathOf, side: side, ratio: b.ratio);
      open = true;
      ahead = load(0);
      for (var i = 0; i <= last; i++) {
        if (_stop) return null;
        if (Platform.isIOS) await Phone.front(); // iOS takes the graphics chip away from apps behind.
        final t = i / fps, k = b.at(t).$1, leaves = _leaves;
        await ahead;
        final r = ui.PictureRecorder();
        pj.paint(Canvas(r), size, b.scenes[k], time: t, ratio: b.ratio);
        final p = r.endRecording();
        // The picture keeps its own hold on the frames it shows, so the next ones can be decoded meanwhile.
        if (i < last) ahead = load(i + 1);
        final im = await p.toImage(size.width.toInt(), size.height.toInt());
        p.dispose();
        final px = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
        im.dispose();
        if (_leaves != leaves) {
          // Left while this frame was being drawn: it may have come out empty.
          await ahead.catchError((_) {});
          ahead = load(i--);
          continue;
        }
        await sent;
        sent = Codecs.I.push(enc!, px!.buffer.asUint8List())..ignore(); // Awaited, errors and all, one frame later.
        onProgress((i + 1) / (last + 1));
      }
      await sent;
      final id = enc!;
      enc = null;
      await Codecs.I.finish(id);
      return out;
    } finally {
      await ahead.catchError((_) {});
      await sent.catchError((_) {});
      if (enc != null) await Codecs.I.cancel(enc);
      if (open) await pj.close();
      await dir.delete(recursive: true).catchError((_) => dir);
    }
  }
}
