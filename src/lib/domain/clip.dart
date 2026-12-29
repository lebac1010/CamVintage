import 'dart:math' as math;

const speeds = [.1, .2, .3, .4, .5, .6, .7, .8, .9, 1.0, 2.0, 4.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0];

/// A stretch of source footage that runs at its own pace. Seconds, in source time.
class Pace {
  const Pace(this.from, this.to, this.speed);
  final double from, to, speed;
  List<double> toJson() => [from, to, speed];
}

/// What was done to a video in time. Colour lives in [Edit], exactly as for a photo.
class Cut {
  Cut({this.start = 0, required this.end, this.length = 0, this.paces = const [], this.reverse = false, this.bounce = false, this.smooth = false, this.volume = 1});
  final double start, end, length;
  final List<Pace> paces;
  final bool reverse, bounce, smooth;
  final double volume;

  Cut copy({double? start, double? end, List<Pace>? paces, bool? reverse, bool? bounce, bool? smooth, double? volume}) => Cut(
      start: start ?? this.start, end: end ?? this.end, length: length, paces: paces ?? this.paces,
      reverse: reverse ?? this.reverse, bounce: bounce ?? this.bounce, smooth: smooth ?? this.smooth, volume: volume ?? this.volume);

  /// Undoes what one step changed, and nothing that other steps did.
  Cut without(Cut before, Cut after) {
    final a = before.toJson(), b = after.toJson(), now = Map<String, Object?>.of(toJson());
    final trimmed = '${a['s']} ${a['e']}' != '${b['s']} ${b['e']}'; // Both ends belong together, or they might cross.
    final kept = '${now['s']} ${now['e']}' == '${b['s']} ${b['e']}';
    for (final k in {...a.keys, ...b.keys}) {
      // What a later step decided anew stays decided.
      if (k == 's' || k == 'e' ? !trimmed || !kept : '${a[k]}' == '${b[k]}' || '${now[k]}' != '${b[k]}') continue;
      a[k] == null ? now.remove(k) : now[k] = a[k];
    }
    final out = Cut.from(now);
    String text(List<Pace> l) => '${[for (final p in l) p.toJson()]}';
    if (text(before.paces) == text(after.paces) || text(paces) == text(after.paces)) return out;
    // Other stretches were given their own pace since: only this step's go back to what they were.
    bool among(Pace p, List<Pace> l) => l.any((x) => x.from == p.from && x.to == p.to && x.speed == p.speed);
    var back = out;
    for (final p in after.paces) {
      if (among(p, before.paces) || !among(p, paces)) continue;
      back = back.pace(p.from, p.to, 1);
      for (final q in before.paces) {
        back = back.pace(math.max(p.from, q.from), math.min(p.to, q.to), q.speed);
      }
    }
    return back;
  }

  /// Lays [speed] over a stretch, trimming whatever it covers.
  Cut pace(double from, double to, double speed) {
    if (to - from < .02) return this;
    final out = <Pace>[];
    for (final p in paces) {
      if (p.to <= from || p.from >= to) {
        out.add(p);
        continue;
      }
      if (p.from < from) out.add(Pace(p.from, from, p.speed));
      if (p.to > to) out.add(Pace(to, p.to, p.speed));
    }
    if (speed != 1) out.add(Pace(from, to, speed));
    out.sort((a, b) => a.from.compareTo(b.from));
    return copy(paces: out);
  }

  /// The trimmed footage cut into pieces of constant speed, gaps filled at 1×.
  late final List<Pace> pieces = () {
    final out = <Pace>[];
    var at = start;
    for (final p in paces) {
      final a = math.max(p.from, start), b = math.min(p.to, end);
      if (b - a <= 0) continue;
      if (a > at) out.add(Pace(at, a, 1));
      out.add(Pace(a, b, p.speed));
      at = b;
    }
    if (end > at) out.add(Pace(at, end, 1));
    return out;
  }();

  late final double once = pieces.fold(0.0, (s, p) => s + (p.to - p.from) / p.speed);
  double get duration => bounce ? once * 2 : once;
  Cut get fresh => Cut(end: length, length: length);
  bool get untouched => start <= 0 && end >= length && paces.isEmpty && !reverse && !bounce && volume == 1;
  double get slowest => pieces.fold(1.0, (s, p) => math.min(s, p.speed));

  /// Output second → source second.
  double sourceAt(double t) {
    t = t.clamp(0.0, duration);
    if (bounce && t > once) t = once * 2 - t;
    if (reverse) t = once - t;
    for (final p in pieces) {
      final d = (p.to - p.from) / p.speed;
      if (t <= d) return p.from + t * p.speed;
      t -= d;
    }
    return end;
  }

  /// Source second → output second, first pass only.
  double outputAt(double s) {
    var t = 0.0;
    for (final p in pieces) {
      if (s >= p.to) {
        t += (p.to - p.from) / p.speed;
      } else {
        if (s > p.from) t += (s - p.from) / p.speed;
        break;
      }
    }
    return reverse ? once - t : t;
  }

  Map<String, Object?> toJson() => {
        's': start, 'e': end, 'len': length, if (paces.isNotEmpty) 'p': [for (final p in paces) p.toJson()],
        if (reverse) 'rev': true, if (bounce) 'bnc': true, if (smooth) 'smo': true, if (volume != 1) 'vol': volume,
      };
  static Cut from(Map j) => Cut(
      start: (j['s'] as num) + .0, end: (j['e'] as num) + .0, length: (j['len'] as num) + .0,
      paces: [for (final p in (j['p'] as List?) ?? const []) Pace((p[0] as num) + .0, (p[1] as num) + .0, (p[2] as num) + .0)],
      reverse: j['rev'] == true, bounce: j['bnc'] == true, smooth: j['smo'] == true, volume: (j['vol'] as num?)?.toDouble() ?? 1);
}
