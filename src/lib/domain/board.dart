import 'dart:math' as math;
import 'dart:ui';

import 'clip.dart';
import 'edit.dart';

enum LayerKind { media, rect, oval, triangle, text }

const blends = <(String, BlendMode)>[
  ('Thường', BlendMode.srcOver), ('Nhân', BlendMode.multiply), ('Lọc sáng', BlendMode.screen), ('Phủ', BlendMode.overlay),
  ('Tối hơn', BlendMode.darken), ('Sáng hơn', BlendMode.lighten), ('Ánh sáng dịu', BlendMode.softLight), ('Ánh sáng gắt', BlendMode.hardLight),
  ('Hiệu số', BlendMode.difference), ('Loại trừ', BlendMode.exclusion), ('Độ chói', BlendMode.luminosity), ('Màu', BlendMode.color),
];

/// A snapshot of a library item placed on a board. Points at the same original file.
class Media {
  const Media(this.file, {this.edit = Edit.empty, this.clip, this.aspect = 1, this.at});
  final String file;
  final Edit edit;
  final Cut? clip;
  final double aspect;

  /// When it was taken, for the date printed in its corner.
  final DateTime? at;
  bool get isVideo => clip != null;
  String get source => edit.healed ?? file;
  Media copy({Edit? edit, Cut? clip, double? aspect}) => Media(file, edit: edit ?? this.edit, clip: clip ?? this.clip, aspect: aspect ?? this.aspect, at: at);
  Map<String, Object?> toJson() => {'f': file, 'e': edit.toJson(), if (clip != null) 'c': clip!.toJson(), 'a': aspect, if (at != null) 'd': at!.millisecondsSinceEpoch};
  static Media from(Map j) => Media(j['f'] as String, edit: Edit.from(j['e'] as Map), clip: j['c'] == null ? null : Cut.from(j['c'] as Map), aspect: (j['a'] as num) + .0, at: j['d'] is int ? DateTime.fromMillisecondsSinceEpoch(j['d'] as int) : null);
}

/// Box is centred on [pos]; everything is a fraction of the board's width, except pos.dy (height).
class Layer {
  const Layer(this.id, this.kind, {this.media, this.pos = const Offset(.5, .5), this.w = .6, this.h = .6, this.angle = 0, this.flipX = false, this.flipY = false,
      this.opacity = 1, this.blend = 0, this.color = 0xFFFF3A20, this.text = '', this.font = 0});
  final int id;
  final LayerKind kind;
  final Media? media;
  final Offset pos;
  final double w, h, angle, opacity;
  final bool flipX, flipY;
  final int blend, color, font;
  final String text;

  Layer copy({int? id, Media? media, Offset? pos, double? w, double? h, double? angle, bool? flipX, bool? flipY, double? opacity, int? blend, int? color, String? text, int? font}) =>
      Layer(id ?? this.id, kind, media: media ?? this.media, pos: pos ?? this.pos, w: w ?? this.w, h: h ?? this.h, angle: angle ?? this.angle,
          flipX: flipX ?? this.flipX, flipY: flipY ?? this.flipY, opacity: opacity ?? this.opacity, blend: blend ?? this.blend, color: color ?? this.color, text: text ?? this.text, font: font ?? this.font);

  bool hit(Offset p, Size s) {
    final d = p - Offset(pos.dx * s.width, pos.dy * s.height);
    final c = math.cos(-angle), n = math.sin(-angle);
    final q = Offset(d.dx * c - d.dy * n, d.dx * n + d.dy * c);
    return q.dx.abs() <= math.max(22, w * s.width / 2) && q.dy.abs() <= math.max(22, h * s.width / 2);
  }

  Map<String, Object?> toJson() => {'i': id, 'k': kind.name, if (media != null) 'm': media!.toJson(), 'x': pos.dx, 'y': pos.dy, 'w': w, 'h': h, 'a': angle,
      if (flipX) 'fx': true, if (flipY) 'fy': true, 'o': opacity, 'b': blend, 'c': color, if (text.isNotEmpty) 't': text, 'n': font};
  static Layer from(Map j) => Layer(j['i'] as int, LayerKind.values.byName(j['k'] as String), media: j['m'] == null ? null : Media.from(j['m'] as Map),
      pos: Offset((j['x'] as num) + .0, (j['y'] as num) + .0), w: (j['w'] as num) + .0, h: (j['h'] as num) + .0, angle: (j['a'] as num) + .0,
      flipX: j['fx'] == true, flipY: j['fy'] == true, opacity: (j['o'] as num) + .0, blend: (j['b'] as int).clamp(0, blends.length - 1), color: j['c'] as int,
      text: (j['t'] as String?) ?? '', font: (j['n'] as int?) ?? 0);
}

class Scene {
  const Scene({this.layers = const [], this.color = 0xFFF4EFE7, this.seconds = 1});
  final List<Layer> layers;
  final int color;
  final double seconds;
  static const minSeconds = .25, maxSeconds = 60.0;
  Scene copy({List<Layer>? layers, int? color, double? seconds}) => Scene(layers: layers ?? this.layers, color: color ?? this.color, seconds: (seconds ?? this.seconds).clamp(minSeconds, maxSeconds));
  Map<String, Object?> toJson() => {'l': [for (final l in layers) l.toJson()], 'c': color, 's': seconds};
  static Scene from(Map j) => Scene(layers: [for (final l in j['l'] as List) Layer.from(l as Map)], color: j['c'] as int, seconds: (j['s'] as num) + .0);
}

/// Boxes are x, y, w, h in unit space of the board.
class Template {
  const Template(this.name, this.boxes);
  final String name;
  final List<(double, double, double, double)> boxes;
}

const templates = <Template>[
  Template('Tràn khung', [(0, 0, 1, 1)]),
  Template('Lề rộng', [(.1, .1, .8, .8)]),
  Template('Chia đôi', [(0, 0, 1, .5), (0, .5, 1, .5)]),
  Template('Song song', [(0, 0, .5, 1), (.5, 0, .5, 1)]),
  Template('Một lớn hai nhỏ', [(.05, .04, .9, .56), (.05, .63, .435, .33), (.515, .63, .435, .33)]),
  Template('Lưới bốn', [(.04, .04, .45, .45), (.51, .04, .45, .45), (.04, .51, .45, .45), (.51, .51, .45, .45)]),
  Template('Ba dải phim', [(.08, .03, .84, .3), (.08, .35, .84, .3), (.08, .67, .84, .3)]),
  Template('Bậc thang', [(.05, .05, .5, .4), (.25, .3, .5, .4), (.45, .55, .5, .4)]),
  Template('Bàn soi', [(.04, .04, .29, .29), (.355, .04, .29, .29), (.67, .04, .29, .29), (.04, .355, .29, .29), (.355, .355, .29, .29), (.67, .355, .29, .29), (.04, .67, .29, .29), (.355, .67, .29, .29), (.67, .67, .29, .29)]),
];

class Board {
  const Board({this.ratio = 9 / 16, this.scenes = const [Scene()], this.movie = false, this.volume = 1});
  final double ratio, volume;
  final List<Scene> scenes;
  final bool movie;
  static const ratios = <(String, double)>[('9:16', 9 / 16), ('1:1', 1), ('16:9', 16 / 9), ('4:5', 4 / 5)];

  double get seconds => scenes.fold(0.0, (s, x) => s + x.seconds);
  Iterable<Media> get media => [for (final s in scenes) for (final l in s.layers) ?l.media];
  int get nextId => scenes.expand((s) => s.layers).fold(0, (m, l) => math.max(m, l.id)) + 1;

  (int, double) at(double t) {
    for (var i = 0; i < scenes.length; i++) {
      if (t < scenes[i].seconds || i == scenes.length - 1) return (i, t.clamp(0, scenes[i].seconds));
      t -= scenes[i].seconds;
    }
    return (0, 0);
  }

  double startOf(int scene) => scenes.take(scene).fold(0.0, (s, x) => s + x.seconds);
  Board copy({double? ratio, List<Scene>? scenes, double? volume}) => Board(ratio: ratio ?? this.ratio, scenes: scenes ?? this.scenes, movie: movie, volume: volume ?? this.volume);
  Board withScene(int i, Scene s) => copy(scenes: [for (var k = 0; k < scenes.length; k++) k == i ? s : scenes[k]]);

  /// Pours media into a template. Whatever does not fit is stacked in the middle.
  static List<Layer> pour(Template t, List<Media> media, double ratio, int firstId) => [
        for (var i = 0; i < media.length; i++)
          if (i < t.boxes.length)
            Layer(firstId + i, LayerKind.media, media: media[i], pos: Offset(t.boxes[i].$1 + t.boxes[i].$3 / 2, t.boxes[i].$2 + t.boxes[i].$4 / 2), w: t.boxes[i].$3, h: t.boxes[i].$4 / ratio)
          else
            Layer(firstId + i, LayerKind.media, media: media[i], w: .5, h: .5 / media[i].aspect),
      ];

  /// One scene per item; videos keep their own length.
  static Board slideshow(List<Media> media, {double ratio = 9 / 16}) => Board(movie: true, ratio: ratio, scenes: [
        for (var i = 0; i < media.length; i++)
          Scene(seconds: (media[i].clip?.duration ?? 1.0).clamp(Scene.minSeconds, Scene.maxSeconds), layers: pour(templates.first, [media[i]], ratio, i + 1)),
      ]);
  static Board collage(List<Media> media, {double ratio = 4 / 5}) {
    final t = templates.where((t) => t.boxes.length >= media.length).fold<Template?>(null, (b, t) => b == null || t.boxes.length < b.boxes.length ? t : b) ?? templates.last;
    return Board(ratio: ratio, scenes: [Scene(layers: pour(t, media, ratio, 1))]);
  }

  Map<String, Object?> toJson() => {'r': ratio, 's': [for (final s in scenes) s.toJson()], if (movie) 'm': true, 'v': volume};
  static Board from(Map j) => Board(ratio: (j['r'] as num) + .0, scenes: [for (final s in j['s'] as List) Scene.from(s as Map)], movie: j['m'] == true, volume: (j['v'] as num?)?.toDouble() ?? 1);
}
