import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';

import '../../data/library.dart';
import '../../domain/board.dart';
import '../../domain/film.dart';
import '../../engine/lab.dart' show Finish;
import '../../engine/reel.dart';
import '../player.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'board_room.dart';
import 'camera.dart';
import 'develop.dart';
import 'export.dart';
import 'publish.dart';
import 'shelf.dart';
import 'viewer.dart';
import '../words.dart';

/// What the loupe is looking for.
class Sieve {
  const Sieve({this.kind, this.edited, this.posted, this.loved = false});
  final Kind? kind;
  final bool? edited, posted;
  final bool loved;
  bool get any => kind != null || edited != null || posted != null || loved;
  bool pass(Photo p) => (kind == null || p.kind == kind) && (edited == null || p.edited == edited) && (posted == null || p.posted == posted) && (!loved || p.loved);
}

/// Red tray above, glowing light table below.
class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => HomeState();
}

class HomeState extends State<Home> {
  Sieve _sieve = const Sieve();
  final _picked = <String>{};
  double _pull = 0;
  bool _importing = false, _raising = false;

  bool get picking => _picked.isNotEmpty;
  void clearPicks() => setState(_picked.clear);

  Future<void> _create() => sheet(context, (c) {
        Act go(IconData i, String t, String note, Future<void> Function() f) => Act(i, t, () {
              closeRoom(c);
              f();
            }, note: note);
        Future<void> board({required bool movie}) async {
          final p = await pickPhotos(context, max: 5, movie: movie);
          if (p != null && p.isNotEmpty && mounted) await newBoard(context, p, movie: movie);
        }

        return Column(mainAxisSize: MainAxisSize.min, children: [
          go(Icons.add_photo_alternate_outlined, 'Nhập ảnh hoặc video', 'Từ thư viện của máy', import),
          go(Icons.photo_camera_outlined, 'Chụp', 'Mở máy ảnh', () => openCamera(context)),
          go(Icons.movie_creation_outlined, 'Dựng phim', 'Ghép ảnh, video và chữ', () => board(movie: true)),
          go(Icons.grid_view_rounded, 'Ghép ảnh', 'Nhiều tấm trên một khung', () => board(movie: false)),
          go(Icons.send_rounded, 'Đăng', 'Instagram, Facebook, Threads, TikTok...', () async {
            final p = await pickPhotos(context, max: 10, movie: true, boards: true);
            if (p != null && p.isNotEmpty && mounted) await publish(context, p);
          }),
          const SizedBox(height: 8),
        ]);
      });

  /// While circling, holding a picture shows it large; anywhere puts it back.
  void _peek(Photo p) {
    final lib = context.library;
    quickLook(context, p.aspect, p.moves ? ReelView(board: p.board ?? boardOf(p.media), pathOf: lib.pathOf) : Still(p, onZoom: (_) {}));
  }

  Future<void> import() async {
    if (_importing) return;
    setState(() => _importing = true); // Pictures may first have to come down from iCloud.
    var files = const <XFile>[];
    try {
      files = await ImagePicker().pickMultipleMedia();
    } catch (e) {
      debugPrint('picker: $e');
      // On iOS one file it cannot read makes the picker give back none.
      final one = Platform.isIOS && e is PlatformException && e.code != 'multiple_request';
      if (mounted) say(context, one ? 'Có tệp không đọc được nên chưa nhập tấm nào. Bỏ tệp đó ra rồi chọn lại.' : 'Chưa mở được thư viện ảnh của máy');
    }
    if (!mounted) return;
    setState(() => _importing = false);
    await _take(files);
  }

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) _recall();
  }

  /// Android may end the app while its picker is open, and hands the pictures over at the next start.
  Future<void> _recall() async {
    try {
      await _take((await ImagePicker().retrieveLostData()).files ?? const []);
    } catch (e) {
      debugPrint('recall: $e');
    }
  }

  Future<void> _take(List<XFile> files) async {
    if (files.isEmpty || !mounted) return;
    final lib = context.library;
    setState(() => _importing = true);
    String? trouble;
    var ok = 0;
    for (final f in files) {
      try {
        await lib.add(f.path);
        ok++;
      } on Unsupported catch (e) {
        trouble = e.message;
      } catch (e) {
        debugPrint('import: $e');
        trouble = 'Có tệp không chép được, có thể máy đã hết chỗ.';
      }
      // The picker hands over its own cached copy.
      if (Platform.isAndroid || f.path.startsWith(Directory.systemTemp.path)) File(f.path).delete().then((x) => Platform.isAndroid ? x.parent.delete() : x).ignore(); // On Android in a folder of its own; one that still holds something stays.
    }
    if (!mounted) return;
    setState(() => _importing = false);
    say(context, trouble == null ? 'Đã đặt $ok tấm lên bàn soi' : (ok == 0 ? trouble : 'Đã nhập $ok tấm. $trouble'));
  }

  void _toggle(String id) {
    final first = _picked.isEmpty;
    setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id));
    if (first) WidgetsBinding.instance.addPostFrameCallback((_) => _clear(id));
  }

  /// The tools come up over the table: on a low screen they would hide the very pictures to choose from.
  void _clear(String id) {
    if (!mounted) return;
    Element? at;
    void look(Element e) => e.widget.key == ValueKey(id) ? at = e : (at == null ? e.visitChildren(look) : null);
    context.visitChildElements(look);
    final box = at?.renderObject;
    if (box is! RenderBox) return;
    final low = box.localToGlobal(Offset(0, box.size.height)).dy, free = MediaQuery.sizeOf(context).height - 240;
    if (low > free) Scrollable.ensureVisible(at!, alignment: .2, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
  }

  Future<void> _filter() async {
    final prefs = context.library.prefs;
    await sheet(context, (c) => StatefulBuilder(builder: (c, set) {
          Widget row<X>(String title, List<X?> items, X? value, String Function(X?) label, Sieve Function(X?) next) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 0), child: Text(title, style: T.strong)),
                Chips<X?>(items: items, value: value, label: label, padding: const EdgeInsets.symmetric(horizontal: 20), onTap: (x) {
                  setState(() => _sieve = next(x));
                  set(() {});
                }),
              ]);
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            row<Kind>('Loại', [null, ...Kind.values], _sieve.kind, (k) => k?.label ?? 'Tất cả', (k) => Sieve(kind: k, edited: _sieve.edited, posted: _sieve.posted, loved: _sieve.loved)),
            row<bool>('Chỉnh sửa', [null, true, false], _sieve.edited, (v) => v == null ? 'Tất cả' : (v ? 'Đã sửa' : 'Chưa sửa'), (v) => Sieve(kind: _sieve.kind, edited: v, posted: _sieve.posted, loved: _sieve.loved)),
            row<bool>('Đăng', [null, true, false], _sieve.posted, (v) => v == null ? 'Tất cả' : (v ? 'Đã đăng' : 'Chưa đăng'), (v) => Sieve(kind: _sieve.kind, edited: _sieve.edited, posted: v, loved: _sieve.loved)),
            SwitchListTile(title: const Text('Chỉ tấm yêu thích', style: T.strong), value: _sieve.loved, onChanged: (v) {
              setState(() => _sieve = Sieve(kind: _sieve.kind, edited: _sieve.edited, posted: _sieve.posted, loved: v));
              set(() {});
            }),
            SwitchListTile(title: const Text('Hiện ký hiệu trên ảnh', style: T.strong), value: prefs.badges, onChanged: (v) {
              prefs.badges = v;
              context.library.touch();
              set(() {});
            }),
            const SizedBox(height: 12),
          ]);
        }));
  }

  List<Photo> get _chosen => [for (final p in context.library.photos) if (_picked.contains(p.id)) p];

  Future<void> _develop() async {
    await Navigator.push(context, Lift(const DevelopRoom()));
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.library;
    return ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final all = lib.photos, shown = all.where(_sieve.pass).toList();
          final seen = {for (final p in shown) p.id};
          _picked.retainWhere(seen.contains); // Nothing may happen to a picture that the filter hides.
          final h = MediaQuery.sizeOf(context).height, across = acrossOf(context);
          return PopScope(
              canPop: !picking,
              onPopInvokedWithResult: (did, _) => did || !TickerMode.valuesOf(context).enabled ? null : clearPicks(),
              child: Stack(children: [
                NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      // Pull the tray down to raise the camera.
                      if (n.metrics.axis != Axis.vertical) return false;
                      final over = math.max(0.0, -n.metrics.pixels);
                      if (n is! ScrollUpdateNotification || _raising) return false;
                      if (n.dragDetails != null) {
                        if (over > 120 && _pull <= 120) Feel.clunk();
                        _pull = over;
                      } else {
                        // Let go. The table springs back through many frames; the camera is raised once.
                        if (_pull > 120) {
                          _raising = true;
                          WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? openCamera(context).whenComplete(() => _raising = false) : null);
                        }
                        _pull = 0;
                      }
                      return false;
                    },
                    child: CustomScrollView(physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()), slivers: [
                      SliverPersistentHeader(delegate: _Hero(all, lib.latent.length, math.min(h * .5, 430), _develop)),
                      SliverToBoxAdapter(
                          child: ColoredBox(
                              color: C.paper,
                              child: DefaultTextStyle.merge(
                                  style: const TextStyle(color: C.ink),
                                  child: Padding(
                                      padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 8, 8),
                                      child: Sides(Row(children: [
                                        Expanded(child: Snug(all.isEmpty ? 'Bàn soi' : 'Bàn soi, ${shown.length} tấm', style: T.title)),
                                        if (_importing) const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: C.ink))),
                                        _InkIcon(Icons.tune_rounded, 'Lọc ảnh', _filter, on: _sieve.any),
                                        _InkIcon(Icons.add_rounded, 'Tạo mới', _create),
                                      ])))))),
                      if (shown.isEmpty)
                        SliverFillRemaining(
                            hasScrollBody: false,
                            child: ColoredBox(
                                color: C.paper,
                                child: Padding(
                                    padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 32, 120),
                                    child: Sides(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(all.isEmpty ? 'Chưa có tấm nào trên bàn. Chụp cuộn đầu tiên, hoặc nhập ảnh có sẵn trong máy.' : 'Không có tấm nào khớp bộ lọc.', style: T.body.copyWith(color: C.ink, fontSize: 17)),
                                      const SizedBox(height: 18),
                                      all.isEmpty
                                          ? FilledButton(style: FilledButton.styleFrom(backgroundColor: C.ink, foregroundColor: C.paper), onPressed: import, child: const Text('Nhập ảnh'))
                                          : FilledButton(style: FilledButton.styleFrom(backgroundColor: C.ink, foregroundColor: C.paper), onPressed: () => setState(() => _sieve = const Sieve()), child: const Text('Bỏ lọc')),
                                    ])))))
                      else
                        DecoratedSliver(
                            decoration: const BoxDecoration(color: C.paper),
                            sliver: SliverPadding(
                                padding: EdgeInsets.only(bottom: picking ? 290 : 150, top: 4),
                                sliver: SliverList.builder(
                                    itemCount: (shown.length / across).ceil(),
                                    itemBuilder: (_, i) => FilmStrip(
                                        across: across,
                                        photos: shown.sublist(i * across, math.min(shown.length, (i + 1) * across)),
                                        row: i,
                                        picked: _picked,
                                        picking: picking,
                                        onTap: (p) => picking ? _toggle(p.id) : Navigator.push(context, Lift(Viewer(ids: [for (final x in shown) x.id], start: p.id))),
                                        onLong: (p) => picking ? _peek(p) : _toggle(p.id))))),
                      if (shown.isNotEmpty) const SliverFillRemaining(hasScrollBody: false, child: ColoredBox(color: C.paper)),
                    ])),
                if (picking) Positioned(left: 0, right: 0, bottom: 0, child: _Tools(_chosen, clearPicks, _picked.length < shown.length ? () => setState(() => _picked.addAll([for (final p in shown) p.id])) : null)),
              ]));
        });
  }
}

Future<void> openCamera(BuildContext c) => Navigator.push(c, Lift(const CameraRoom()));

class _InkIcon extends StatelessWidget {
  const _InkIcon(this.icon, this.label, this.onTap, {this.on = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool on;
  @override
  Widget build(BuildContext context) =>
      Theme(data: hienTheme(dark: false), child: Builder(builder: (_) => RoundIcon(icon, label, onTap, on: on)));
}

class _Hero extends SliverPersistentHeaderDelegate {
  _Hero(this.photos, this.latent, this.h, this.onDevelop);
  final List<Photo> photos;
  final int latent;
  final double h;
  final VoidCallback onDevelop;
  @override
  double get maxExtent => h;
  @override
  double get minExtent => 0;
  @override
  bool shouldRebuild(_Hero o) => o.photos != photos || o.latent != latent || o.h != h;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final lib = context.library, t = (shrink / h).clamp(0.0, 1.0);
    final last = photos.where((p) => !p.moves).firstOrNull ?? photos.firstOrNull;
    final film = Film.byId(lib.prefs.film) ?? films.first;
    return ClipRect(
        child: OverflowBox(
            maxHeight: h,
            minHeight: h,
            alignment: Alignment.topCenter,
            child: DefaultTextStyle.merge(
                style: const TextStyle(color: C.paper),
                child: Transform.translate(
                    offset: Offset(0, -shrink * .55),
                    child: Tray(
                        light: 1 - t * .7,
                        child: SafeArea(
                            bottom: false,
                            // Some phones keep a strip along the side for themselves: only what is left is shared out.
                            child: LayoutBuilder(builder: (context, room) => Stack(children: [
                              PositionedDirectional(
                                  end: -6,
                                  top: 26,
                                  bottom: 26,
                                  width: room.maxWidth * .6,
                                  child: Center(
                                      child: last == null
                                          ? Canister(film, yaw: -.2, pull: .75)
                                          : GestureDetector(
                                              onTap: () => Navigator.push(context, Lift(Viewer(ids: [for (final p in photos) p.id], start: last.id))),
                                              child: Semantics(
                                                  button: true,
                                                  label: tr('Tấm mới nhất'),
                                                  child: Padding(
                                                      padding: const EdgeInsets.all(18),
                                                      child: PrintCard(lean: .055, child: AspectRatio(aspectRatio: last.aspect.clamp(.62, 1.6), child: thumbOf(lib.thumb(last))))))))),
                              PositionedDirectional(
                                  start: 20,
                                  bottom: 26,
                                  width: room.maxWidth * .46,
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    ConstrainedBox(constraints: BoxConstraints(maxWidth: room.maxWidth * .34), child: FittedBox(fit: BoxFit.scaleDown, child: Text('Retro\nReel', semanticsLabel: 'RetroReel', style: T.display.copyWith(fontSize: 64, height: 1, shadows: const [Shadow(color: Color(0xCC140506), blurRadius: 22)])))),
                                    const SizedBox(height: 10),
                                    Text(
                                        latent > 0 ? '$latent kiểu đang nằm trong cuộn, chưa ai thấy.' : (last == null ? 'Kéo xuống để mở máy ảnh.' : 'Máy đang lắp ${film.name}.'),
                                        style: T.body.copyWith(shadows: const [Shadow(color: Color(0xEE140506), blurRadius: 10)])),
                                    if (latent > 0) ...[
                                      const SizedBox(height: 12),
                                      FilledButton(style: FilledButton.styleFrom(backgroundColor: C.paper, foregroundColor: C.ink), onPressed: onDevelop, child: const Text('Tráng cuộn')),
                                    ],
                                  ])),
                            ]))))))));
  }
}

/// Three frames of 135 film with its edge print.
class FilmStrip extends StatelessWidget {
  const FilmStrip({super.key, this.across = 3, required this.photos, required this.row, required this.picked, required this.picking, required this.onTap, required this.onLong});
  final List<Photo> photos;
  final int row, across;
  final Set<String> picked;
  final bool picking;
  final ValueChanged<Photo> onTap, onLong;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final w = b.maxWidth, cell = (w - 12 - 5 * (across - 1)) / across, bar = math.max(18.0, cell * .17);
        return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: RepaintBoundary(
                child: CustomPaint(
                    painter: _Rebate(bar, row, across, photos.isEmpty ? '' : (photos.first.edit.stock?.name ?? 'RetroReel')),
                    child: SizedBox(
                        height: cell + bar * 2,
                        child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: bar),
                            child: Row(textDirection: TextDirection.ltr, children: [
                              for (var i = 0; i < photos.length; i++) ...[
                                if (i > 0) const SizedBox(width: 5),
                                SizedBox.square(dimension: cell, child: _Frame(photos[i], key: ValueKey(photos[i].id), order: row * across + i, picked: picked.contains(photos[i].id), picking: picking, onTap: () => onTap(photos[i]), onLong: () => onLong(photos[i]))),
                              ]
                            ]))))));
      });
}

class _Rebate extends CustomPainter {
  _Rebate(this.bar, this.row, this.across, this.name);
  final double bar;
  final int row, across;
  final String name;
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF12100E));
    final hole = Paint()..color = C.paper;
    final step = bar * .82, hw = bar * .42, hh = bar * .42;
    for (var x = step * .3; x < s.width; x += step) {
      for (final y in [bar * .1, s.height - bar * .1 - hh]) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, hw, hh), Radius.circular(bar * .09)), hole);
      }
    }
    final st = TextStyle(fontFamily: 'Saira', fontFamilyFallback: Finish.fonts, fontWeight: FontWeight.w500, fontSize: bar * .34, height: 1, color: const Color(0xFFF2953A));
    for (var i = 0; i < across; i++) {
      final tp = TextPainter(text: TextSpan(text: i == 0 ? '${row * across + 1}   ${Film.big(name)}' : '${row * across + i + 1}', style: st, locale: Finish.locale), textDirection: TextDirection.ltr)..layout();
      tp.paint(c, Offset(10 + i * s.width / across, bar * .61));
    }
  }

  @override
  bool shouldRepaint(_Rebate o) => o.bar != bar || o.row != row || o.across != across || o.name != name;
}

final _seen = <String>{};

/// A frame arrives as a negative and turns positive.
class _Frame extends StatelessWidget {
  const _Frame(this.p, {super.key, required this.order, required this.picked, required this.picking, required this.onTap, required this.onLong});
  final Photo p;
  final int order;
  final bool picked, picking;
  final VoidCallback onTap, onLong;

  static ColorFilter _negative(double t) {
    final k = 1 - 2 * t; // 1 = positive, -1 = negative
    return ColorFilter.matrix([k, 0, 0, 0, 255 * t, 0, k, 0, 0, 225 * t, 0, 0, k, 0, 190 * t, 0, 0, 0, 1, 0]);
  }

  @override
  Widget build(BuildContext context) {
    final fresh = _seen.add('${p.id}_${p.rev}') && !calmOf(context) && !const bool.fromEnvironment('still');
    final image = thumbOf(context.library.thumb(p));
    final badges = context.library.prefs.badges;
    final time = p.moves ? '${p.seconds.round() ~/ 60}:${(p.seconds.round() % 60).toString().padLeft(2, '0')}' : null;
    return Press(
        label: [p.kind.label, if (p.loved) 'yêu thích', if (p.edited) 'đã sửa', 'ngày ${p.when.day} tháng ${p.when.month}'].join(', '),
        selected: picking ? picked : null,
        onTap: onTap,
        onLong: onLong,
        scale: .96,
        child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
          if (fresh)
            TweenAnimationBuilder(
                tween: Tween(begin: 1.0, end: 0.0),
                duration: Duration(milliseconds: 520 + math.min(order, 11) * 70),
                curve: const Interval(.35, 1, curve: Curves.easeInOutCubic),
                child: image,
                builder: (_, t, child) => ColorFiltered(colorFilter: _negative(t), child: child))
          else
            image,
          if (badges) ...[
            if (time != null || p.kind == Kind.collage)
              Positioned(
                  right: 5,
                  bottom: 4,
                  child: Row(children: [
                    Icon(p.kind == Kind.video ? Icons.videocam_rounded : (p.kind == Kind.montage ? Icons.movie_rounded : Icons.grid_view_rounded), size: 13, color: Colors.white, shadows: _halo),
                    if (time != null) Text(' $time', style: T.label.copyWith(fontSize: 12, color: Colors.white, shadows: _halo)),
                  ])),
            if (p.loved) const Positioned(left: 5, bottom: 4, child: Icon(Icons.favorite_rounded, size: 14, color: Colors.white, shadows: _halo)),
            if (p.posted) const Positioned(right: 5, top: 5, child: Icon(Icons.send_rounded, size: 13, color: Colors.white, shadows: _halo)),
            if (p.edited && !p.isBoard) const Positioned(left: 5, top: 5, child: Icon(Icons.tune_rounded, size: 13, color: Colors.white, shadows: _halo)),
          ],
          Positioned.fill(
              child: IgnorePointer(
                  child: TweenAnimationBuilder(
                      tween: Tween(end: picked ? 1.0 : 0.0), duration: const Duration(milliseconds: 260), curve: Curves.easeOut, builder: (_, t, _) => t == 0 ? const SizedBox() : CustomPaint(painter: _Grease(t, order))))),
        ]));
  }
}

const _halo = [Shadow(color: Color(0xCC000000), blurRadius: 5)];

/// The red wax pencil an editor uses to circle a keeper.
class _Grease extends CustomPainter {
  _Grease(this.t, this.seed);
  final double t;
  final int seed;
  @override
  void paint(Canvas c, Size s) {
    final path = Path();
    const n = 46;
    for (var i = 0; i <= n * t; i++) {
      final a = i / n * (math.pi * 2 + .5) - 2 + seed % 3, w = 1 + .035 * math.sin(i * .9 + seed) - i / n * .05;
      final o = Offset(s.width / 2 + math.cos(a) * s.width * .47 * w, s.height / 2 + math.sin(a) * s.height * .45 * w);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    c.drawPath(path, p..color = const Color(0x66FFFFFF)..strokeWidth = 7);
    c.drawPath(path, p..color = const Color(0xFFE8210C)..strokeWidth = 4.6);
  }

  @override
  bool shouldRepaint(_Grease o) => o.t != t;
}

/// Everything that can happen to several pictures at once.
class _Tools extends StatelessWidget {
  static bool _busy = false; // One batch at a time.
  const _Tools(this.photos, this.done, this.all);
  final List<Photo> photos;
  final VoidCallback done;
  final VoidCallback? all;

  @override
  Widget build(BuildContext context) {
    final lib = context.library, one = photos.length == 1 ? photos.first : null;
    final editable = photos.where((p) => !p.isBoard).toList();
    Future<bool> batch(Future<void> Function() f) async {
      if (_busy || !context.mounted) return false;
      _busy = true;
      try {
        return await attempt(context, f);
      } finally {
        _busy = false;
      }
    }

    Future<void> apply(String what, Future<void> Function(Photo) f) async {
      if (editable.any((p) => !p.edit.isEmpty) && !await sure(context, 'Ghi đè chỉnh sửa?', 'Vài tấm đã có chỉnh sửa. Màu sẽ được thay, còn khung cắt, chữ và nét cọ vẫn giữ nguyên.', 'Ghi đè')) return;
      final ok = await batch(() async {
        for (final p in editable) {
          await f(p);
        }
      });
      if (ok && context.mounted) say(context, what);
      if (ok) done();
    }

    return Material(
        color: C.ink,
        child: SafeArea(
            top: false,
            child: DefaultTextStyle.merge(
                style: const TextStyle(color: C.paper),
                child: IconTheme.merge(
                    data: const IconThemeData(color: C.paper),
                    child: Theme(
                        data: hienTheme(),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Row(children: [
                            const SizedBox(width: 20),
                            Expanded(child: Snug('Đã khoanh ${photos.length} tấm', style: T.strong)),
                            if (all != null) TextButton(onPressed: all, child: const Text('Khoanh hết')),
                            TextButton(onPressed: done, child: const Text('Bỏ khoanh')),
                            const SizedBox(width: 8),
                          ]),
                          SizedBox(
                              height: 82,
                              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
                                _tool(Icons.ios_share_rounded, 'Xuất', () => exportSheet(context, photos)),
                                _tool(Icons.send_rounded, 'Đăng', () => publish(context, photos)),
                                _tool(Icons.movie_creation_outlined, 'Dựng phim', () => newBoard(context, photos, movie: true)),
                                _tool(Icons.grid_view_rounded, 'Ghép ảnh', () => newBoard(context, photos, movie: false)),
                                if (one != null && !one.isBoard && !one.edit.recipe.isEmpty)
                                  _tool(Icons.content_copy_rounded, 'Chép màu', () {
                                    lib.clipboard = one.edit.recipe;
                                    say(context, 'Đã chép màu. Khoanh tấm khác rồi chọn Dán màu.');
                                    done();
                                  }),
                                if (lib.clipboard != null && editable.isNotEmpty) _tool(Icons.content_paste_rounded, 'Dán màu', () => apply('Đã dán màu', (p) => lib.commit(p.id, p.edit.withRecipe(lib.clipboard!)))),
                                if (editable.isNotEmpty)
                                  _tool(Icons.auto_awesome_motion_outlined, 'Công thức', () async {
                                    final r = await pickRecipe(context);
                                    if (r != null && context.mounted) await apply('Đã pha theo ${r.name}', (p) => lib.commit(p.id, p.edit.withRecipe(r.edit)));
                                  }),
                                _tool(Icons.copy_all_rounded, 'Nhân bản', () async {
                                  final ok = await batch(() async {
                                    for (final p in photos) {
                                      if (lib.byId(p.id) != null) await lib.duplicate(p.id);
                                    }
                                  });
                                  if (ok) done();
                                }),
                                _tool(Icons.delete_outline_rounded, 'Xóa', () async {
                                  if (!await sure(context, 'Xóa ${photos.length} tấm?', 'Ảnh gốc và mọi chỉnh sửa trong RetroReel sẽ mất. Bản đã lưu vào máy không bị ảnh hưởng.', 'Xóa')) return;
                                  if (await batch(() => lib.remove([for (final p in photos) p.id]))) done();
                                }),
                              ])),
                        ]))))));
  }

  Widget _tool(IconData i, String t, VoidCallback f) => Press(
      label: t,
      onTap: f,
      child: SizedBox(width: 78, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(i, size: 23), const SizedBox(height: 7), Snug(t, centered: true, style: T.label.copyWith(fontSize: 12.5))])));
}

/// Opens the cutting room with the chosen pictures already on the table. Five at a time.
Future<void> newBoard(BuildContext c, List<Photo> photos, {required bool movie}) async {
  final ok = photos.where((p) => movie ? !p.isBoard : p.kind == Kind.photo).toList();
  if (ok.isEmpty) return say(c, movie ? 'Hãy khoanh ảnh hoặc video' : 'Ảnh ghép chỉ nhận ảnh tĩnh');
  if (ok.length > 5 && !await sure(c, 'Tiếp tục với 5 tấm đầu?', 'Mỗi lần thêm tối đa 5 tấm. Bạn có thể thêm tiếp trong bàn dựng.', 'Tiếp tục')) return;
  if (!c.mounted) return;
  final m = [for (final p in ok.take(5)) p.media];
  await Navigator.push(c, Lift(BoardRoom(board: movie ? Board.slideshow(m) : Board.collage(m))));
}
