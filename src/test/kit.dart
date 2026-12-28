import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:hien/engine/lab.dart';

Future<void> loadFonts() async {
  for (final (fam, files) in [
    ('Manrope', ['Manrope-Regular', 'Manrope-Medium', 'Manrope-SemiBold']),
    ('BeVietnam', ['BeVietnamPro-Regular', 'BeVietnamPro-Medium', 'BeVietnamPro-SemiBold']),
    ('Saira', ['SairaExtraCondensed-Medium', 'SairaExtraCondensed-Bold']),
  ]) {
    final l = FontLoader(fam);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync())));
    }
    await l.load();
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  }
}

Future<void> shot(ui.Image im, String name) async {
  final b = await im.toByteData(format: ui.ImageByteFormat.png);
  File('build/shots/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(b!.buffer.asUint8List());
}

Future<ui.Image> canvas(int w, int h, void Function(ui.Canvas) f) {
  final r = ui.PictureRecorder();
  f(ui.Canvas(r));
  return r.endRecording().toImage(w, h);
}

Future<Plate> plate(int n, {int side = 1200}) => Lab.I.open('test/fixtures/photo$n.jpg', longSide: side);
