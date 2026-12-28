import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hien/domain/board.dart';
import 'package:hien/domain/clip.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/engine/reel.dart';

/// How long an export takes on this phone, without any test machinery in the way:
/// flutter build apk --release -t integration_test/bench.dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xFF330000)));
  try {
    await Lab.load();
    final dir = await Directory.systemTemp.createTemp('bench');
    for (final (w, h) in [(1280, 720), (1920, 1080)]) {
      final src = '${dir.path}/src$w.mp4';
      final id = await Codecs.I.encode(src, w, h, 30);
      final px = Uint8List(w * h * 4);
      for (var f = 0; f < 60; f++) {
        for (var i = 0, n = w * h; i < n; i++) {
          final x = i % w, y = i ~/ w;
          px[i * 4] = x * 255 ~/ w;
          px[i * 4 + 1] = y * 255 ~/ h;
          px[i * 4 + 2] = (x + f * 8) & 255;
          px[i * 4 + 3] = 255;
        }
        await Codecs.I.push(id, px);
      }
      await Codecs.I.finish(id);
      final b = boardOf(Media(src, edit: const Edit(film: 'neon'), clip: Cut(end: 2, length: 2), aspect: w / h));
      for (var round = 0; round < 2; round++) {
        final t = Stopwatch()..start();
        final out = await Cutter().run(b, (s) => s, File('${dir.path}/out.mp4'), side: w);
        final p = await Codecs.I.probe(out!.path);
        debugPrint('BENCH $w: ${t.elapsedMilliseconds} ms for ${p.seconds.toStringAsFixed(2)} s');
      }
    }
    await dir.delete(recursive: true);
  } catch (e, s) {
    debugPrint('BENCH failed $e\n$s');
  }
  try {
    final cams = await availableCameras();
    for (final x in cams) {
      final c = CameraController(x, ResolutionPreset.high, enableAudio: false);
      await c.initialize();
      debugPrint('BENCH lens ${x.name} ${x.lensDirection.name}: ${await const MethodChannel('hien/lens').invokeMethod('range', {'id': x.name})}');
      await c.dispose();
    }
  } catch (e) {
    debugPrint('BENCH lens failed $e');
  }
  debugPrint('BENCH done');
}
