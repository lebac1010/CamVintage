import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show PlatformException;
import 'package:hien/engine/reel.dart';

import 'kit.dart';

/// Stand-in phone codecs: every frame says which source second it is.
class FakeCodecs implements Codecs {
  int opened = 0, closed = 0, pushed = 0;
  final asked = <double>[];
  double seconds = 4;
  bool sound = true;
  int? cancelled;

  /// The longest side this phone's encoder takes.
  int most = 9999;
  int mixed = 0;

  /// The frames, counted from the first ever pushed, at which Android takes the encoder away.
  final taken = <int>{};
  Duration lag = Duration.zero;
  String? pcmGiven;
  (int, int)? size;
  @override
  Future<Probe> probe(String path) async => Probe(const ui.Size(320, 180), seconds, 30, sound);
  @override
  Future<int> open(String path, int side) async => ++opened;
  @override
  Future<ui.Image> frame(int id, double s) {
    asked.add(s);
    return canvas(320, 180, (c) {
      c.drawColor(ui.Color.fromARGB(255, (s * 60).clamp(0, 255).toInt(), 90, 160), ui.BlendMode.src);
      c.drawCircle(ui.Offset(40 + s * 60, 90), 34, ui.Paint()..color = const ui.Color(0xFFFFE08A));
    });
  }

  @override
  Future<void> close(int id) async => closed++;
  @override
  Future<int> pcm(String path, String out, double from, double to) async {
    mixed++;
    if (lag > Duration.zero) await Future.delayed(lag);
    if (!sound) return 0;
    final n = ((to - from) * 44100).round();
    await File(out).writeAsBytes(Int16List.fromList([for (var i = 0; i < n * 2; i++) 8000]).buffer.asUint8List());
    return n;
  }

  @override
  Future<int> encode(String path, int w, int h, int fps, {String? pcm, DateTime? at, (double, double)? place}) async {
    if (w > most || h > most) throw PlatformException(code: 'reel');
    size = (w, h);
    pcmGiven = pcm;
    await File(path).writeAsBytes([0]);
    return 9;
  }

  @override
  Future<void> push(int id, Uint8List rgba) async {
    if (rgba.length != size!.$1 * size!.$2 * 4) throw StateError('size');
    pushed++;
    if (taken.contains(pushed)) throw PlatformException(code: 'reel', message: 'IllegalStateException');
  }

  @override
  Future<void> finish(int id) async {}
  @override
  Future<void> cancel(int id) async => cancelled = id;
}
