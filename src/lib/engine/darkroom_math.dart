import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../domain/edit.dart';
import '../domain/film.dart';
import 'lab.dart';

/// Numbers read off a photo on the device. Nothing leaves the phone.
class Reading {
  const Reading({required this.low, required this.mid, required this.high, required this.mean, required this.sat, required this.warm,
    required this.skin, required this.green, required this.blue});
  final double low, mid, high, mean, sat, warm, skin, green, blue;

  static Future<Reading> of(Plate p) async {
    final d = await p.blur.toByteData();
    return ofBytes(d!.buffer.asUint8List());
  }

  static Reading ofBytes(Uint8List b) {
    final hist = List.filled(256, 0);
    final n = b.length ~/ 4;
    double sum = 0, sat = 0, warm = 0, skin = 0, green = 0, blue = 0;
    for (var i = 0; i < n; i++) {
      final r = b[i * 4], g = b[i * 4 + 1], l = b[i * 4 + 2];
      final y = (.2126 * r + .7152 * g + .0722 * l).round().clamp(0, 255);
      hist[y]++;
      sum += y;
      final mx = math.max(r, math.max(g, l)), mn = math.min(r, math.min(g, l));
      final s = mx == 0 ? 0.0 : (mx - mn) / mx;
      sat += s;
      warm += (r - l) / 255;
      if (r > g && g > l && s > .15 && s < .65 && r > 80 && (r - g) < 90 && (r - g) > 12) skin++;
      if (g > r && g >= l && s > .18) green++;
      if (l > r && l >= g && s > .18) blue++;
    }
    double q(double f) {
      var c = 0;
      for (var i = 0; i < 256; i++) {
        c += hist[i];
        if (c >= n * f) return i / 255;
      }
      return 1;
    }

    return Reading(low: q(.02), mid: q(.5), high: q(.98), mean: sum / n / 255, sat: sat / n, warm: warm / n, skin: skin / n, green: green / n, blue: blue / n);
  }

  /// "Đo sáng": four gentle corrections, never a filter.
  Edit meter(Edit e) {
    final ev = (math.log(.46 / mid.clamp(.06, .95)) / math.ln2 * .32).clamp(-.35, .45);
    final span = high - low;
    return e
        .set(Tool.exposure, ev)
        .set(Tool.contrast, ((.86 - span) * .7).clamp(-.12, .35))
        .set(Tool.shadows, ((.05 - low) * 1.6 + (mean < .35 ? .22 : 0)).clamp(-.1, .4))
        .set(Tool.highlights, high > .97 ? -.28 : (high < .8 ? .15 : 0));
  }

  /// Ranks film families for this scene.
  List<Film> suggest([int count = 6]) {
    final score = <Family, double>{
      Family.face: skin * 3.2,
      Family.night: (.42 - mean) * 3 + (high - mid) * .5,
      Family.sun: (mean - .45) * 1.6 + green * .9 + blue * .8,
      Family.street: .42 + (.5 - (mean - .45).abs()) * .4,
      Family.mono: (.2 - sat) * 2.4 + .12,
      Family.past: .3 + warm.abs() * .6,
      Family.odd: green * .5 + .08,
    };
    final fam = score.keys.toList()..sort((a, b) => score[b]!.compareTo(score[a]!));
    final out = <Film>[];
    final want = [3, 2, 1];
    for (var i = 0; i < 3; i++) {
      final list = films.where((f) => f.family == fam[i]).toList()
        ..sort((a, b) => _fit(b).compareTo(_fit(a)));
      out.addAll(list.take(want[i]));
    }
    return out.take(count).toList();
  }

  double _fit(Film f) {
    // Low-contrast scenes like contrasty stock; cold scenes like warm stock, and the reverse.
    final flat = 1 - (high - low);
    return f.con * flat * 2 - f.hi[2] * -warm * 6 + (mean < .35 ? f.hal : 0) - (skin > .2 ? f.grain : 0);
  }
}

class _Job {
  const _Job(this.px, this.w, this.h, this.mask, this.mw, this.mh);
  final TransferableTypedData px, mask;
  final int w, h, mw, mh;
}

/// Object removal: PatchMatch inpainting over a pyramid, then real pixels are copied at full resolution.
Future<ui.Image> removeObject(ui.Image src, List<List<ui.Offset>> strokes, double radius) async {
  final k = 512 / math.max(src.width, src.height);
  final mw = (src.width * k).round(), mh = (src.height * k).round();
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  final s = ui.Size(mw + .0, mh + .0);
  for (final p in strokes) {
    c.drawPath(
        Lab.strokePath(p, s),
        ui.Paint()
          ..color = const ui.Color(0xFFFFFFFF)
          ..style = ui.PaintingStyle.stroke
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          ..strokeWidth = math.max(3, radius * s.shortestSide * 2));
  }
  final pic = rec.endRecording();
  final mi = await pic.toImage(mw, mh);
  pic.dispose();
  final mb = (await mi.toByteData())!.buffer.asUint8List();
  mi.dispose();
  final m = Uint8List(mw * mh);
  for (var i = 0; i < m.length; i++) {
    m[i] = mb[i * 4 + 3] > 40 ? 1 : 0;
  }
  final px = (await src.toByteData())!.buffer.asUint8List();
  final out = await compute(_inpaint, _Job(TransferableTypedData.fromList([px]), src.width, src.height, TransferableTypedData.fromList([m]), mw, mh));
  final buf = await ui.ImmutableBuffer.fromUint8List(out.materialize().asUint8List());
  final desc = ui.ImageDescriptor.raw(buf, width: src.width, height: src.height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await desc.instantiateCodec();
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
    desc.dispose();
    buf.dispose();
  }
}

TransferableTypedData _inpaint(_Job j) {
  final px = j.px.materialize().asUint8List(), mask = j.mask.materialize().asUint8List();
  return TransferableTypedData.fromList([inpaintRgba(px, j.w, j.h, mask, j.mw, j.mh)]);
}

/// Pure function, tested directly. [mask] is mw*mh with 1 where pixels must be replaced.
Uint8List inpaintRgba(Uint8List px, int w, int h, Uint8List mask, int mw, int mh) {
  var x0 = mw, y0 = mh, x1 = -1, y1 = -1;
  for (var y = 0; y < mh; y++) {
    for (var x = 0; x < mw; x++) {
      if (mask[y * mw + x] == 0) continue;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
    }
  }
  if (x1 < 0) return px;
  // Work window: the hole plus room to find matching texture around it.
  final pad = math.max(28, (math.max(x1 - x0, y1 - y0) * 1.1).round());
  x0 = math.max(0, x0 - pad);
  y0 = math.max(0, y0 - pad);
  x1 = math.min(mw - 1, x1 + pad);
  y1 = math.min(mh - 1, y1 + pad);
  final ww = x1 - x0 + 1, wh = y1 - y0 + 1;
  final sx = w / mw, sy = h / mh;
  final img = Float32List(ww * wh * 3);
  final hole = Uint8List(ww * wh);
  for (var y = 0; y < wh; y++) {
    for (var x = 0; x < ww; x++) {
      final i = y * ww + x;
      hole[i] = mask[(y + y0) * mw + x + x0];
      // Box average of the covered source pixels.
      final ax = ((x + x0) * sx).floor(), ay = ((y + y0) * sy).floor();
      final bx = math.min(w, math.max(ax + 1, ((x + x0 + 1) * sx).floor())), by = math.min(h, math.max(ay + 1, ((y + y0 + 1) * sy).floor()));
      var r = 0, g = 0, b = 0, n = 0;
      for (var yy = ay; yy < by; yy++) {
        for (var xx = ax; xx < bx; xx++) {
          final o = (yy * w + xx) * 4;
          r += px[o];
          g += px[o + 1];
          b += px[o + 2];
          n++;
        }
      }
      if (n == 0) n = 1;
      img[i * 3] = r / n;
      img[i * 3 + 1] = g / n;
      img[i * 3 + 2] = b / n;
    }
  }
  final nnf = _solve(img, hole, ww, wh, math.Random(7));
  final out = Uint8List.fromList(px);
  final fx0 = (x0 * sx).floor(), fy0 = (y0 * sy).floor(), fx1 = math.min(w, ((x1 + 1) * sx).ceil()), fy1 = math.min(h, ((y1 + 1) * sy).ceil());
  double holeAt(double x, double y) {
    final ix = x.floor(), iy = y.floor();
    double at(int a, int b) => hole[b.clamp(0, wh - 1) * ww + a.clamp(0, ww - 1)] + .0;
    final tx = x - ix, ty = y - iy;
    return (at(ix, iy) * (1 - tx) + at(ix + 1, iy) * tx) * (1 - ty) + (at(ix, iy + 1) * (1 - tx) + at(ix + 1, iy + 1) * tx) * ty;
  }

  for (var y = fy0; y < fy1; y++) {
    for (var x = fx0; x < fx1; x++) {
      final lx = (x + .5) / sx - x0 - .5, ly = (y + .5) / sy - y0 - .5;
      final a = math.min(1.0, holeAt(lx, ly) * 2);
      if (a <= 0) continue;
      double r = 0, g = 0, b = 0, sum = 0;
      final ix = lx.floor(), iy = ly.floor();
      for (var dy = 0; dy < 2; dy++) {
        for (var dx = 0; dx < 2; dx++) {
          final cx = (ix + dx).clamp(0, ww - 1).toInt(), cy = (iy + dy).clamp(0, wh - 1).toInt();
          final t = nnf[cy * ww + cx];
          final wt = (dx == 0 ? 1 - (lx - ix) : lx - ix) * (dy == 0 ? 1 - (ly - iy) : ly - iy) + 1e-4;
          final qx = (x + ((t % ww) - cx) * sx).round().clamp(0, w - 1).toInt(), qy = (y + ((t ~/ ww) - cy) * sy).round().clamp(0, h - 1).toInt();
          final o = (qy * w + qx) * 4;
          r += px[o] * wt;
          g += px[o + 1] * wt;
          b += px[o + 2] * wt;
          sum += wt;
        }
      }
      final o = (y * w + x) * 4;
      out[o] = (px[o] * (1 - a) + r / sum * a).round();
      out[o + 1] = (px[o + 1] * (1 - a) + g / sum * a).round();
      out[o + 2] = (px[o + 2] * (1 - a) + b / sum * a).round();
    }
  }
  return out;
}

/// Returns, for every pixel, the index of the pixel it should be copied from.
Int32List _solve(Float32List img, Uint8List hole, int w, int h, math.Random rnd) {
  const half = 3;
  Int32List? prev;
  if (math.min(w, h) > 40) {
    final w2 = w ~/ 2, h2 = h ~/ 2;
    final i2 = Float32List(w2 * h2 * 3), m2 = Uint8List(w2 * h2);
    for (var y = 0; y < h2; y++) {
      for (var x = 0; x < w2; x++) {
        double n = 0;
        final c = [0.0, 0.0, 0.0];
        for (var d = 0; d < 4; d++) {
          final o = (y * 2 + (d >> 1)) * w + x * 2 + (d & 1);
          if (hole[o] == 1) {
            m2[y * w2 + x] = 1;
            continue;
          }
          n++;
          for (var k = 0; k < 3; k++) {
            c[k] += img[o * 3 + k];
          }
        }
        for (var k = 0; k < 3; k++) {
          i2[(y * w2 + x) * 3 + k] = n == 0 ? 0 : c[k] / n;
        }
      }
    }
    prev = _solve(i2, m2, w2, h2, rnd);
    // Seed this level's hole from the coarser answer.
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final o = y * w + x;
        if (hole[o] == 0) continue;
        final int py = math.min(y ~/ 2, h2 - 1), px = math.min(x ~/ 2, w2 - 1);
        final p = py * w2 + px;
        for (var k = 0; k < 3; k++) {
          img[o * 3 + k] = i2[p * 3 + k];
        }
      }
    }
    final up = Int32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final t = prev[math.min(y ~/ 2, h2 - 1) * w2 + math.min(x ~/ 2, w2 - 1)];
        up[y * w + x] = math.min((t ~/ w2) * 2 + (y & 1), h - 1) * w + math.min((t % w2) * 2 + (x & 1), w - 1);
      }
    }
    prev = up;
  } else {
    _diffuse(img, hole, w, h);
  }
  final valid = <int>[], todo = <int>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final o = y * w + x;
      if (hole[o] == 1) {
        todo.add(o);
      } else if (x >= half && y >= half && x < w - half && y < h - half) {
        var ok = true;
        for (var dy = -half; ok && dy <= half; dy += half) {
          for (var dx = -half; dx <= half; dx += half) {
            if (hole[o + dy * w + dx] == 1) {
              ok = false;
              break;
            }
          }
        }
        if (ok) valid.add(o);
      }
    }
  }
  final nnf = Int32List(w * h);
  for (var i = 0; i < nnf.length; i++) {
    nnf[i] = i;
  }
  if (valid.isEmpty) return nnf;
  final isValid = Uint8List(w * h);
  for (final v in valid) {
    isValid[v] = 1;
  }
  double cost(int a, int b, double best) {
    final ax = a % w, ay = a ~/ w, bx = b % w, by = b ~/ w;
    double d = 0;
    for (var dy = -half; dy <= half; dy++) {
      final y1 = (ay + dy).clamp(0, h - 1), y2 = (by + dy).clamp(0, h - 1);
      for (var dx = -half; dx <= half; dx++) {
        final p = (y1 * w + (ax + dx).clamp(0, w - 1)) * 3, q = (y2 * w + (bx + dx).clamp(0, w - 1)) * 3;
        final r = img[p] - img[q], g = img[p + 1] - img[q + 1], l = img[p + 2] - img[q + 2];
        d += r * r + g * g + l * l;
      }
      if (d >= best) return d;
    }
    return d;
  }

  final best = Float64List(w * h);
  for (final o in todo) {
    final t = prev?[o];
    nnf[o] = t != null && isValid[t] == 1 ? t : valid[rnd.nextInt(valid.length)];
  }
  for (var pass = 0; pass < 5; pass++) {
    for (final o in todo) {
      best[o] = cost(o, nnf[o], double.infinity);
    }
    for (var it = 0; it < 2; it++) {
      final fwd = it.isEven;
      final dir = fwd ? -1 : 1;
      for (var n = 0; n < todo.length; n++) {
        final o = todo[fwd ? n : todo.length - 1 - n], x = o % w, y = o ~/ w;
        void test(int c) {
          if (c < 0 || c >= isValid.length || isValid[c] == 0) return;
          final d = cost(o, c, best[o]);
          if (d < best[o]) {
            best[o] = d;
            nnf[o] = c;
          }
        }

        if (x + dir >= 0 && x + dir < w) test(nnf[o + dir] - dir);
        if (y + dir >= 0 && y + dir < h) test(nnf[o + dir * w] - dir * w);
        for (var r = math.max(w, h) ~/ 2; r > 1; r ~/= 2) {
          final cx = (nnf[o] % w + rnd.nextInt(2 * r + 1) - r).clamp(0, w - 1), cy = (nnf[o] ~/ w + rnd.nextInt(2 * r + 1) - r).clamp(0, h - 1);
          test(cy * w + cx);
        }
      }
    }
    // Each hole pixel becomes the vote of the patches that overlap it.
    final next = Float32List(todo.length * 3);
    for (var n = 0; n < todo.length; n++) {
      final o = todo[n], x = o % w, y = o ~/ w;
      double r = 0, g = 0, b = 0, s = 0;
      for (var dy = -half; dy <= half; dy++) {
        for (var dx = -half; dx <= half; dx++) {
          final nx = x + dx, ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
          final p = ny * w + nx;
          if (hole[p] == 0) continue;
          final t = nnf[p] - dy * w - dx;
          if (t < 0 || t >= hole.length || hole[t] == 1) continue;
          final wt = 1 / (1 + best[p] * .002);
          r += img[t * 3] * wt;
          g += img[t * 3 + 1] * wt;
          b += img[t * 3 + 2] * wt;
          s += wt;
        }
      }
      for (var k = 0; k < 3; k++) {
        next[n * 3 + k] = s == 0 ? img[o * 3 + k] : (k == 0 ? r : (k == 1 ? g : b)) / s;
      }
    }
    for (var n = 0; n < todo.length; n++) {
      for (var k = 0; k < 3; k++) {
        img[todo[n] * 3 + k] = next[n * 3 + k];
      }
    }
  }
  return nnf;
}

void _diffuse(Float32List img, Uint8List hole, int w, int h) {
  double r = 0, g = 0, b = 0, n = 0;
  for (var i = 0; i < hole.length; i++) {
    if (hole[i] == 1) continue;
    r += img[i * 3];
    g += img[i * 3 + 1];
    b += img[i * 3 + 2];
    n++;
  }
  if (n == 0) return;
  for (var i = 0; i < hole.length; i++) {
    if (hole[i] == 0) continue;
    img[i * 3] = r / n;
    img[i * 3 + 1] = g / n;
    img[i * 3 + 2] = b / n;
  }
  for (var it = 0; it < 80; it++) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final o = y * w + x;
        if (hole[o] == 0) continue;
        final int l = math.max(0, x - 1), r = math.min(w - 1, x + 1), u = math.max(0, y - 1), d = math.min(h - 1, y + 1);
        for (var k = 0; k < 3; k++) {
          img[o * 3 + k] = (img[(y * w + l) * 3 + k] + img[(y * w + r) * 3 + k] + img[(u * w + x) * 3 + k] + img[(d * w + x) * 3 + k]) / 4;
        }
      }
    }
  }
}
