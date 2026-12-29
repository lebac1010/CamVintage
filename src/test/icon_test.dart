import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/ui/widgets/parts.dart';

import 'kit.dart';

/// Draws the app icon from the same shader the app uses. Output: build/shots/icon_*.png
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const film = Film('icon', 'RetroReel', 400, Family.sun, '', Color(0xFFF4EFE7), Color(0xFFFF3A20));
  test('icon', () async {
    await loadFonts();
    await Lab.load();
    void cassette(Canvas c, double side) {
      c.save();
      c.translate(-side * .06, 0);
      CanisterPainter(film, Lab.I.canister.fragmentShader(), yaw: -.12, pitch: .14, pull: .35).paint(c, Size(side, side));
      c.restore();
    }

    const red = RadialGradient(center: Alignment(.5, -.7), radius: 1.35, colors: [Color(0xFFFF4A2C), Color(0xFFC4170A), Color(0xFF4A0706)], stops: [0, .45, 1]);
    const r = Rect.fromLTWH(0, 0, 1024, 1024);
    await shot(await canvas(1024, 1024, (c) {
      c.drawRect(r, Paint()..shader = red.createShader(r));
      c.translate(-154, -154);
      cassette(c, 1332);
    }), 'icon_full');
    await shot(await canvas(1024, 1024, (c) => cassette(c, 1024)), 'icon_front');
    await shot(await canvas(1024, 1024, (c) => c.drawRect(r, Paint()..shader = red.createShader(r))), 'icon_back');
  });
}
