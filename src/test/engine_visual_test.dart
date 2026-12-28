import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hien/domain/edit.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/engine/lab.dart';
import 'package:hien/ui/widgets/parts.dart';

import 'kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadFonts();
    await Lab.load();
  });

  test('film sheet', () async {
    for (final n in [1, 2]) {
      final p = await plate(n, side: 500);
      const w = 200.0, h = 150.0;
      final im = await canvas(1600, (films.length / 8).ceil() * 175, (c) {
        for (var i = 0; i < films.length; i++) {
          c.save();
          c.translate(i % 8 * w, i ~/ 8 * 175.0);
          c.clipRect(const Rect.fromLTWH(0, 0, 200, 175));
          Lab.I.paint(c, const Size(w - 4, h), p, Edit(film: films[i].id, crop: n == 2 ? const Rect.fromLTWH(0, .2, 1, .6) : Edit.empty.crop), Lab.I.newShader());
          Finish.text(films[i].name, 20, const Color(0xFFFFFFFF)).paint(c, const Offset(4, h));
          c.restore();
        }
      });
      await shot(im, 'films_$n');
    }
  });

  test('baths, gauges and faults', () async {
    final p = await plate(2, side: 700), q = await plate(1, side: 700);
    final e = [
      for (final s in Soak.values) Edit(film: Film.byId('via-he')!.dip(s).id),
      for (final s in Soak.values) Edit(film: Film.byId('than')!.dip(s).id),
      for (final f in [Frame.super8, Frame.cine16, Frame.roll120, Frame.torn]) Edit(film: 'xoai', frame: f),
      const Edit(film: 'cot-den', fx: Fx.reel8, fxAmount: .9),
      const Edit(film: 'sen', fx: Fx.scan, fxAmount: .9),
    ];
    final im = await canvas(1800, 1000, (c) {
      for (var i = 0; i < e.length; i++) {
        final pl = i < 12 ? p : q, full = Finish.outer(e[i].content(pl.size), e[i].frame), k = 290 / full.longestSide;
        c.save();
        c.translate(i % 6 * 300.0, i ~/ 6 * 330.0);
        Finish.paint(c, full * k, pl, e[i], Lab.I.newShader(), time: .4);
        c.restore();
      }
    });
    await shot(im, 'baths');
  });

  test('every film takes every bath', () {
    expect(films.length * Soak.values.length, greaterThan(200));
    final seen = <String>{};
    for (final f in films) {
      for (final s in Soak.values) {
        final d = f.dip(s);
        expect((d.base, d.soak, Film.byId(d.id)), (f.id, s, d));
        expect(d.dip(Soak.normal), same(f));
        expect(seen.add('${d.sat} ${d.con} ${d.grain} ${d.lift} ${d.gam} ${d.gain} ${d.sh} ${d.hi} ${d.mix}'), isTrue, reason: d.id);
      }
    }
  });

  test('cassettes', () async {
    final im = await canvas(1600, 760, (c) {
      c.drawColor(const Color(0xFF26090A), BlendMode.src);
      for (var i = 0; i < 8; i++) {
        c.save();
        c.translate(i % 4 * 400.0, i ~/ 4 * 380.0);
        CanisterPainter(films[i * 5], Lab.I.canister.fragmentShader(), yaw: -.5 + i * .16, pull: i / 7).paint(c, const Size(400, 380));
        c.restore();
      }
    });
    await shot(im, 'cassettes');
  });

  test('looks', () async {
    final p = await plate(3, side: 700);
    final e = [
      const Edit(),
      const Edit(film: 'neon', fx: Fx.vhs, fxAmount: .9),
      const Edit(film: 'xoai', leak: Leak.side, frame: Frame.white),
      const Edit(film: 'than', dust: .8, scratch: .8, burnEdge: .7),
      const Edit(film: 'phuong', fx: Fx.kaleido),
      const Edit(film: 'ccd', frame: Frame.instant, stamp: true),
      const Edit(film: 'via-he', frame: Frame.rebate, leak: Leak.prism),
      Edit(film: 'lua', turns: 1, values: const {Tool.straighten: .5, Tool.skewX: .6}, captions: const [Caption('Đà Lạt\nmùa mưa', size: .16)]),
      const Edit(fx: Fx.tri, frame: Frame.gallery),
    ];
    final ims = [for (final x in e) await Lab.I.render(p, x, longSide: 500, date: DateTime(2026, 12, 27))];
    final im = await canvas(1560, 1560, (c) {
      c.drawColor(const Color(0xFF555555), BlendMode.src);
      for (var i = 0; i < ims.length; i++) {
        c.drawImage(ims[i], Offset(i % 3 * 520.0 + 10, i ~/ 3 * 520.0 + 10), Paint());
      }
    });
    await shot(im, 'looks');
  });
}
