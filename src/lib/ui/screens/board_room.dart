import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import '../../data/library.dart';
import '../../domain/board.dart';
import '../scope.dart';
import '../player.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'editor.dart';
import 'editor_panels.dart' show inkColors;
import 'export.dart';
import 'shelf.dart';
import '../words.dart';

Layer? _clip;

/// The cutting table: scenes along the bottom, layers in the frame. Collage is the same table with one scene.
class BoardRoom extends StatefulWidget implements Booth {
  const BoardRoom({super.key, required this.board, this.id});
  final Board board;
  final String? id;
  @override
  State<BoardRoom> createState() => _BoardRoomState();
}

class _BoardRoomState extends State<BoardRoom> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late Board b = widget.board;
  late final _steps = <Board>[widget.board];
  int _at = 0, _scene = 0, _sel = -1, _dial = 0;
  late String? _id = widget.id;
  late final head = Playhead(b, context.library.pathOf, this, side: 900);
  Layer? _from;
  bool _snapX = false, _snapY = false, _tickX = false, _tickY = false, _saving = false;
  bool _saved = true;

  Scene get _s => b.scenes[_scene];
  Layer? get _layer => _s.layers.where((l) => l.id == _sel).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The phone may end the app while it is away: the table waits on disk until the door is closed properly.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) _halt();
    if (s != AppLifecycleState.paused) return;
    // A layer being coloured in its own room belongs to the board as well.
    final now = _inside == null ? b : b.withScene(_scene, _s.copy(layers: [for (final x in _s.layers) x.id == _inside!.id ? _inside! : x]));
    if (_id == null || !_saved || _inside != null) context.library.layBoard(now, _id);
  }

  Layer? _inside;

  /// Stops the film and stays with the scene it stopped at, so fingers land on what is seen.
  void _halt() {
    if (!head.playing) return;
    head.pause();
    setState(() {
      _scene = head.at.$1;
      _sel = -1;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    head.dispose();
    _strip.dispose();
    super.dispose();
  }

  void _live(Board n) {
    setState(() => b = n);
    head.update(n, sound: false);
  }

  void _commit([Board? n]) {
    if (n != null) b = n;
    if (identical(b, _steps[_at])) return;
    if (jsonEncode(b.toJson()) == jsonEncode(_steps[_at].toJson())) return _sync(); // Nothing to take back.
    _steps.removeRange(_at + 1, _steps.length);
    _steps.add(b);
    if (_steps.length > 80) _steps.removeAt(0);
    _at = _steps.length - 1;
    _saved = false;
    _sync();
  }

  void _sync() {
    _scene = _scene.clamp(0, b.scenes.length - 1);
    if (_layer == null) _sel = -1;
    head.update(b);
    if (head.at.$1 != _scene) head.seek(b.startOf(_scene) + .001);
    setState(() {});
  }

  void _go(int i) {
    _at = i;
    b = _steps[i];
    _saved = false;
    _sync();
  }

  void _put(Layer l, {bool live = false}) {
    final n = b.withScene(_scene, _s.copy(layers: [for (final x in _s.layers) x.id == l.id ? l : x]));
    live ? _live(n) : _commit(n);
  }

  void _addLayers(List<Layer> l) {
    _commit(b.withScene(_scene, _s.copy(layers: [..._s.layers, ...l])));
    setState(() => _sel = l.last.id);
  }

  void _choose(int i) {
    setState(() {
      _scene = i;
      _sel = -1;
    });
    head.seek(b.startOf(i) + .001);
  }

  Future<void> _addMedia({Layer? swap}) async {
    final picks = await pickPhotos(context, max: swap == null ? 5 : 1, movie: b.movie);
    if (picks == null || picks.isEmpty) return;
    if (swap != null) return _put(swap.copy(media: picks.first.media));
    var id = b.nextId;
    _addLayers([for (final p in picks) Layer(id++, LayerKind.media, media: p.media, w: .6, h: .6 / p.aspect, pos: Offset(.5 + (id % 3 - 1) * .06, .5 + (id % 3 - 1) * .06))]);
  }

  Future<void> _add() {
    _halt();
    return sheet(context, (c) {
        void run(VoidCallback f) {
          closeRoom(c);
          f();
        }

        return Column(mainAxisSize: MainAxisSize.min, children: [
          Act(Icons.photo_outlined, b.movie ? 'Ảnh hoặc video' : 'Ảnh', () => run(_addMedia)),
          Act(Icons.title_rounded, 'Chữ', () => run(() async {
                final t = await askText(context, 'Chữ', max: 256, yes: 'Đặt lên khung', lines: 4);
                if (t != null && t.isNotEmpty) _addLayers([Layer(b.nextId, LayerKind.text, text: t, w: .8, h: .2)]);
              })),
          for (final (k, t, i) in const [(LayerKind.rect, 'Chữ nhật', Icons.rectangle_outlined), (LayerKind.oval, 'Bầu dục', Icons.circle_outlined), (LayerKind.triangle, 'Tam giác', Icons.change_history_rounded)])
            Act(i, t, () => run(() => _addLayers([Layer(b.nextId, k, w: .4, h: .4)]))),
          if (_clip != null) Act(Icons.content_paste_rounded, 'Dán lớp đã chép', () => run(() => _addLayers([_clip!.copy(id: b.nextId, pos: _clip!.pos + const Offset(.04, .04))]))),
          const SizedBox(height: 10),
        ]);
      });
  }

  Future<void> _layout() {
    _halt();
    return sheet(
      context,
      (c) => StatefulBuilder(
          builder: (c, set) => SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('Khung và mẫu', style: T.title)),
                Chips<(String, double)>(
                    items: Board.ratios,
                    value: Board.ratios.where((r) => (r.$2 - b.ratio).abs() < .01).firstOrNull ?? ('', 0),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    label: (r) => r.$1,
                    onTap: (r) {
                      _commit(b.copy(ratio: r.$2));
                      set(() {});
                    }),
                SizedBox(
                    height: 118,
                    child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                      for (final t in templates)
                        Press(
                            label: t.name,
                            onTap: () {
                              // Pictures flow into the new boxes; shapes and words stay put.
                              final m = [for (final l in _s.layers) if (l.kind == LayerKind.media) l], o = [for (final l in _s.layers) if (l.kind != LayerKind.media) l];
                              if (m.isEmpty) {
                                closeRoom(c); // The words would lie behind the sheet.
                                return say(context, 'Thêm ảnh trước, rồi chọn mẫu');
                              }
                              final p = Board.pour(t, [for (final l in m) l.media!], b.ratio, 0);
                              _commit(b.withScene(_scene, _s.copy(layers: [for (var i = 0; i < m.length; i++) m[i].copy(pos: p[i].pos, w: p[i].w, h: p[i].h, angle: 0), ...o])));
                              closeRoom(c);
                            },
                            child: SizedBox(
                                width: 92,
                                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  SizedBox(
                                      width: 62,
                                      height: 72,
                                      child: DecoratedBox(
                                          decoration: BoxDecoration(border: Border.all(color: c.soft)),
                                          child: Stack(children: [for (final x in t.boxes) Positioned(left: x.$1 * 60 + 1, top: x.$2 * 70 + 1, width: x.$3 * 60 - 2, height: x.$4 * 70 - 2, child: ColoredBox(color: c.fg.withValues(alpha: .4)))]))),
                                  const SizedBox(height: 6),
                                  Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(fontSize: 12)),
                                ]))),
                    ])),
                Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 0), child: Text('Màu nền', style: T.strong)),
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Swatches(inkColors, _s.color, (v) {
                      _commit(b.withScene(_scene, _s.copy(color: v)));
                      set(() {});
                    })),
                if (b.scenes.length > 1)
                  TextButton(
                      onPressed: () {
                        _commit(b.copy(scenes: [for (final s in b.scenes) s.copy(color: _s.color)]));
                        closeRoom(c);
                      },
                      child: const Text('Dùng màu này cho mọi cảnh')),
                const SizedBox(height: 14),
              ]))));
  }

  Future<void> _sceneMenu(int i) => sheet(
      context,
      (c) => StatefulBuilder(builder: (c, set) {
            void run(VoidCallback f) {
              closeRoom(c);
              f();
            }

            final s = b.scenes[i];
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('Cảnh ${i + 1}', style: T.title)),
              Ring(
                  label: 'Thời lượng cảnh',
                  min: 0,
                  max: 1,
                  zero: _toDial(1),
                  value: _toDial(s.seconds),
                  show: (v) => '${dec(_fromDial(v), 2)} giây',
                  onChanged: (v) => _live(b.withScene(i, s.copy(seconds: _fromDial(v)))),
                  onEnd: () {
                    _commit();
                    set(() {});
                  }),
              Act(Icons.done_all_rounded, 'Áp dụng thời lượng cho mọi cảnh', () => run(() => _commit(b.copy(scenes: [for (final x in b.scenes) x.copy(seconds: b.scenes[i].seconds)])))),
              Act(Icons.copy_all_rounded, 'Nhân bản cảnh', () => run(() {
                    var id = b.nextId;
                    _scene = i + 1;
                    _commit(b.copy(scenes: [...b.scenes.take(i + 1), s.copy(layers: [for (final l in s.layers) l.copy(id: id++)]), ...b.scenes.skip(i + 1)]));
                  })),
              Act(Icons.delete_outline_rounded, 'Xóa cảnh', b.scenes.length < 2 ? null : () => run(() => _commit(b.copy(scenes: [for (var k = 0; k < b.scenes.length; k++) if (k != i) b.scenes[k]]))), danger: true),
              const SizedBox(height: 10),
            ]);
          }));

  // Quarter of a second to a minute on one dial: finer where it matters.
  static double _toDial(double s) => math.log(s / Scene.minSeconds) / math.log(Scene.maxSeconds / Scene.minSeconds);
  static double _fromDial(double v) => (Scene.minSeconds * math.pow(Scene.maxSeconds / Scene.minSeconds, v) * 20).round() / 20;

  Future<Photo?> _store() async {
    final lib = context.library;
    _halt();
    setState(() => _saving = true);
    final made = b; // Undo still answers while this is written.
    try {
      if (_id == null) {
        _id = (await lib.addBoard(made)).id;
      } else if (!_saved) {
        await lib.commitBoard(_id!, made);
      }
      _saved = identical(made, b);
      if (_saved) await lib.layBoard(null);
      return lib.byId(_id!);
    } catch (e) {
      debugPrint('board: $e');
      if (mounted) say(context, 'Chưa lưu được bản dựng');
      return null;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_id != null && _saved) return closeRoom(context);
    final v = await askKeep(context);
    if (v == null || !mounted) return;
    if (v == 1 && await _store() == null) return;
    if (!mounted) return;
    await context.library.layBoard(null);
    if (mounted) closeRoom(context);
  }

  // ------------------------------------------------------------------ stage

  Widget _stage() => LayoutBuilder(builder: (_, c) {
        final s = c.biggest;
        return Listener(
            onPointerDown: (d) => _down = _from == null ? d.localPosition : null,
            child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (head.playing) return _halt();
              final hit = _s.layers.reversed.where((l) => l.hit(d.localPosition, s)).firstOrNull;
              setState(() => _sel = hit?.id ?? -1);
              if (hit != null) Feel.tick();
            },
            onDoubleTapDown: (d) {
              _halt();
              setState(() => _sel = _s.layers.reversed.where((l) => l.hit(d.localPosition, s)).firstOrNull?.id ?? -1);
            },
            onDoubleTap: () => _layer?.media == null ? null : _editMedia(_layer!),
            onScaleStart: (d) {
              _halt();
              final now = _layer, at = d.pointerCount == 1 ? _down ?? d.localFocalPoint : d.localFocalPoint;
              _down = null;
              if (now == null || !now.hit(at, s)) {
                final hit = _s.layers.reversed.where((l) => l.hit(at, s)).firstOrNull;
                if (hit != null) setState(() => _sel = hit.id);
              }
              _from = _layer;
              _start = d.localFocalPoint;
            },
            onScaleUpdate: (d) {
              final f = _from;
              if (f == null) return;
              final g = d.localFocalPoint - _start;
              var p = Offset(f.pos.dx + g.dx / s.width, f.pos.dy + g.dy / s.height);
              final w = (f.w * d.scale).clamp(.04, 4.0), k = w / f.w, h = f.h * k;
              var a = f.angle + d.rotation;
              final q = (a / (math.pi / 4)).round() * math.pi / 4;
              if ((a - q).abs() < .05) a = q;
              // Centre lines, then edges.
              double snap(double v, double half) => [.5, half, 1 - half].firstWhere((t) => (v - t).abs() < .013, orElse: () => v);
              final x = a == 0 ? snap(p.dx, w / 2) : ((p.dx - .5).abs() < .013 ? .5 : p.dx), y = a == 0 ? snap(p.dy, h * b.ratio / 2) : ((p.dy - .5).abs() < .013 ? .5 : p.dy);
              final sx = x != p.dx, sy = y != p.dy;
              if ((sx && !_tickX) || (sy && !_tickY)) Feel.tap();
              _tickX = sx;
              _tickY = sy;
              _snapX = sx && x == .5; // The line drawn is the middle one.
              _snapY = sy && y == .5;
              p = Offset(x.clamp(-.2, 1.2), y.clamp(-.2, 1.2));
              _put(f.copy(pos: p, w: w, h: h, angle: a), live: true);
            },
            onScaleEnd: (_) {
              _from = null;
              _snapX = _snapY = _tickX = _tickY = false;
              _commit();
            },
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: BoardPainter(head)))),
              if (!head.playing) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Marks(_layer, _snapX, _snapY)))),
              if (_s.layers.isEmpty && !head.playing) Center(child: FilledButton(onPressed: _add, child: const Text('Thêm vào khung'))),
            ])));
      });
  Offset _start = Offset.zero;
  Offset? _down; // Where the finger landed: a drag is only known some way further on.

  Future<void> _editMedia(Layer l) async {
    head.pause();
    final lib = context.library;
    var open = true; // The room goes on for a moment while it slides away.
    final m = await Navigator.push<Media>(context, Lift(EditorRoom.layer(l.media!, onStep: (m) => open ? _inside = l.copy(media: m) : null)));
    open = false;
    _inside = null;
    if (_id != null && _saved) lib.layBoard(null).ignore(); // Laid down while the layer was open, and no longer needed.
    if (m == null || !mounted) return;
    // A box that had the shape of its picture takes the new shape; one cut to a template keeps it.
    final own = (l.w / l.h / l.media!.aspect - 1).abs() < .03;
    _put(l.copy(media: m, h: own ? l.w / m.aspect : null));
  }

  void _order(Layer l, int by) {
    final list = [..._s.layers], i = list.indexWhere((x) => x.id == l.id), j = (i + by).clamp(0, list.length - 1);
    list.insert(j, list.removeAt(i));
    _commit(b.withScene(_scene, _s.copy(layers: list)));
  }

  Widget _layerTools(Layer l) {
    final v = l.media?.clip;
    final dials = ['Độ mờ', 'Hòa trộn', if (l.media == null) 'Màu', if (v != null) 'Âm lượng'];
    final d = dials[_dial.clamp(0, dials.length - 1)];
    return Column(children: [
      SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            if (l.media != null) RoundIcon(Icons.tune_rounded, 'Tráng màu lớp này', () => _editMedia(l)),
            if (l.media != null) RoundIcon(Icons.swap_horiz_rounded, 'Thay ảnh', () => _addMedia(swap: l)),
            if (l.kind == LayerKind.text)
              RoundIcon(Icons.edit_outlined, 'Sửa chữ', () async {
                final t = await askText(context, 'Chữ', initial: l.text, max: 256, yes: 'Xong', lines: 4);
                if (t != null && t.isNotEmpty) _put(l.copy(text: t));
              }),
            if (l.kind == LayerKind.text) RoundIcon(Icons.text_fields_rounded, 'Đổi phông', () => _put(l.copy(font: (l.font + 1) % 3))),
            RoundIcon(Icons.flip_to_front_rounded, 'Đưa lên', () => _order(l, 1)),
            RoundIcon(Icons.flip_to_back_rounded, 'Đưa xuống', () => _order(l, -1)),
            RoundIcon(Icons.flip_rounded, 'Gương ngang', () => _put(l.copy(flipX: !l.flipX)), on: l.flipX),
            RotatedBox(quarterTurns: 1, child: RoundIcon(Icons.flip_rounded, 'Lật dọc', () => _put(l.copy(flipY: !l.flipY)), on: l.flipY)),
            RoundIcon(Icons.copy_rounded, 'Chép lớp', () {
              _clip = l;
              say(context, 'Đã chép lớp. Dán được ở cảnh khác.');
            }),
            RoundIcon(Icons.copy_all_rounded, 'Nhân bản lớp', () => _addLayers([l.copy(id: b.nextId, pos: l.pos + const Offset(.05, .05))])),
            RoundIcon(Icons.delete_outline_rounded, 'Xóa lớp', () => _commit(b.withScene(_scene, _s.copy(layers: [for (final x in _s.layers) if (x.id != l.id) x])))),
          ])),
      Chips<String>(items: dials, value: d, label: (x) => x, onTap: (x) => setState(() => _dial = dials.indexOf(x))),
      Expanded(
          child: Center(
              child: switch (d) {
        'Độ mờ' => Ring(key: ValueKey('o${l.id}'), label: d, min: 0, zero: 1, value: l.opacity, onChanged: (x) => _put(l.copy(opacity: x), live: true), onEnd: _commit),
        'Âm lượng' => Ring(key: ValueKey('v${l.id}'), label: d, min: 0, max: 2, zero: 1, value: v!.volume, onChanged: (x) => _put(l.copy(media: l.media!.copy(clip: v.copy(volume: x))), live: true), onEnd: _commit),
        'Màu' => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Swatches(inkColors, l.color, (x) => _put(l.copy(color: x)))),
        _ => Chips<int>(items: [for (var i = 0; i < blends.length; i++) i], value: l.blend, label: (i) => blends[i].$1, onTap: (i) => _put(l.copy(blend: i))),
      })),
    ]);
  }

  final _strip = ScrollController();

  Widget _scenes() => Column(children: [
        SizedBox(
            height: 92,
            child: Row(children: [
              Expanded(child: ReorderableListView.builder(
                scrollController: _strip,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                buildDefaultDragHandles: false,
                itemCount: b.scenes.length,
                onReorderItem: (i, j) {
                  final l = [...b.scenes];
                  l.insert(j, l.removeAt(i));
                  _scene = j;
                  _commit(b.copy(scenes: l));
                },
                itemBuilder: (_, i) {
                  final s = b.scenes[i], m = s.layers.where((l) => l.media != null).firstOrNull?.media, on = i == _scene;
                  final thumb = m == null ? null : context.library.photos.where((p) => p.file == m.file).firstOrNull;
                  return ReorderableDelayedDragStartListener(
                      key: ValueKey('$i${s.hashCode}'),
                      index: i,
                      child: Press(
                          label: 'Cảnh ${i + 1}, ${s.seconds} giây',
                          selected: on,
                          onTap: () => on ? _sceneMenu(i) : _choose(i),
                          child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Container(
                                    width: 58,
                                    height: 58,
                                    decoration: BoxDecoration(color: Color(s.color), border: Border.all(color: on ? C.red : Colors.transparent, width: 3)),
                                    child: thumb == null ? null : thumbOf(context.library.thumb(thumb))),
                                const SizedBox(height: 4),
                                Text('${dec(s.seconds, s.seconds % 1 == 0 ? 0 : 2)}s', style: T.label.copyWith(fontSize: 12, color: on ? context.fg : context.soft)),
                              ]))));
                })),
              // Stays in reach however long the film grows.
              RoundIcon(Icons.add_rounded, 'Thêm cảnh', () {
                final n = b.copy(scenes: [...b.scenes, Scene(color: _s.color)]);
                _scene = b.scenes.length;
                _commit(n);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_strip.hasClients) _strip.animateTo(_strip.position.maxScrollExtent, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
                });
              }),
              const SizedBox(width: 6),
            ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('Chạm cảnh đang chọn để đổi thời lượng. Giữ và kéo để đổi chỗ.', textAlign: TextAlign.center, style: T.label.copyWith(fontSize: 12.5, color: context.soft, fontWeight: FontWeight.w400))),
        if (b.media.any((m) => m.isVideo)) Expanded(child: Center(child: Ring(label: 'Âm lượng chung', min: 0, max: 2, zero: 1, value: b.volume, show: (v) => 'Tiếng ${(v * 100).round()}', onChanged: (v) => _live(b.copy(volume: v)), onEnd: _commit))),
      ]);

  @override
  Widget build(BuildContext context) => booth(Builder(
      builder: (context) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (did, _) => did ? null : _leave(),
          child: Scaffold(
              resizeToAvoidBottomInset: false, // Words are written in a window of their own; the board keeps its size behind it.
              body: SafeArea(
                  child: Column(children: [
            SizedBox(
                height: 56,
                child: Row(children: [
                  const SizedBox(width: 6),
                  RoundIcon(Icons.close_rounded, 'Đóng', _leave),
                  RoundIcon(Icons.dashboard_customize_outlined, 'Khung, mẫu và nền', _layout),
                  const Spacer(),
                  RoundIcon(Icons.undo_rounded, 'Hoàn tác', _at > 0 ? () => _go(_at - 1) : null),
                  RoundIcon(Icons.redo_rounded, 'Làm lại', _at < _steps.length - 1 ? () => _go(_at + 1) : null),
                  const Spacer(),
                  SizedBox(
                      height: 42,
                      child: FilledButton(
                          style: FilledButton.styleFrom(minimumSize: const Size(64, 42), padding: const EdgeInsets.symmetric(horizontal: 18)),
                          onPressed: _saving
                              ? null
                              : () async {
                                  final p = await _store();
                                  if (p != null && context.mounted) await exportSheet(context, [p]);
                                },
                          child: const Text('Xuất'))),
                  const SizedBox(width: 12),
                ])),
            Expanded(child: Padding(padding: const EdgeInsets.all(18), child: Center(child: AspectRatio(aspectRatio: b.ratio, child: ListenableBuilder(listenable: head, builder: (_, _) => _stage()))))),
            SizedBox(
                height: 54,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (b.movie)
                    ListenableBuilder(
                        listenable: head,
                        builder: (_, _) => Row(children: [
                              RoundIcon(head.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, head.playing ? 'Dừng' : 'Phát', () {
                                if (head.playing) return _halt();
                                setState(() => _sel = -1);
                                head.play();
                              }),
                              const SizedBox(width: 6),
                              Text('${dec(head.t)} / ${dec(b.seconds)}', style: T.dial.copyWith(fontSize: 18)),
                              const SizedBox(width: 16),
                            ])),
                  OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)), onPressed: _add, icon: const Icon(Icons.add_rounded, size: 20), label: const Text('Thêm')),
                ])),
            SizedBox(
                height: b.movie || _layer != null ? 198 : 60,
                child: _layer != null
                    ? _layerTools(_layer!)
                    : b.movie
                        ? _scenes()
                        : Container(alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 22), child: Text('Chạm một lớp để chỉnh. Chạm hai lần để tráng màu.', textAlign: TextAlign.center, style: T.label.copyWith(color: context.soft)))),
          ]))))));
}

class _Marks extends CustomPainter {
  _Marks(this.l, this.x, this.y);
  final Layer? l;
  final bool x, y;
  @override
  void paint(Canvas c, Size s) {
    final g = Paint()..color = const Color(0xFF29B6F6)..strokeWidth = 1.2;
    if (x) c.drawLine(Offset(s.width / 2, 0), Offset(s.width / 2, s.height), g);
    if (y) c.drawLine(Offset(0, s.height / 2), Offset(s.width, s.height / 2), g);
    final q = l;
    if (q == null) return;
    c.save();
    c.translate(q.pos.dx * s.width, q.pos.dy * s.height);
    c.rotate(q.angle);
    final r = Rect.fromCenter(center: Offset.zero, width: q.w * s.width, height: q.h * s.width);
    c.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = C.red);
    for (final o in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
      c.drawCircle(o, 6, Paint()..color = Colors.white);
      c.drawCircle(o, 6, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = C.red);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Marks o) => o.l != l || o.x != x || o.y != y;
}

/// 1 to keep the board, 0 to let it go, null to go back.
Future<int?> askKeep(BuildContext c) => showDialog<int>(
    context: c,
    builder: (c) => AlertDialog(title: Text('Giữ bản nháp?', style: T.title.copyWith(fontSize: 22)), content: const Text('Bản dựng sẽ nằm trên bàn soi, mở ra sửa tiếp lúc nào cũng được.', style: T.body), actions: [
          TextButton(onPressed: () => closeRoom(c, 0), child: const Text('Bỏ')),
          FilledButton(onPressed: () => closeRoom(c, 1), child: const Text('Giữ')),
        ]));

/// Offers the board that was on the table when the app was last closed from outside.
Future<void> offerBoard(BuildContext c) async {
  final lib = c.library, left = await lib.laidBoard();
  if (left == null || !c.mounted) return;
  final (b, id) = left;
  final v = await askKeep(c) ?? 1; // No answer keeps it: there is room for one draft only, and the next board would take it.
  if (v == 1 && (!c.mounted || !await attempt(c, () => id == null || lib.byId(id) == null ? lib.addBoard(b) : lib.commitBoard(id, b)))) return;
  await lib.layBoard(null);
}

/// Picks library items without leaving the current room.
Future<List<Photo>?> pickPhotos(BuildContext c, {int max = 1, bool movie = false, bool boards = false}) {
  final lib = c.library, picked = <Photo>[];
  final all = lib.photos.where((p) => boards || (!p.isBoard && (movie || p.kind == Kind.photo))).toList();
  if (all.isEmpty) {
    say(c, 'Bàn soi chưa có ảnh phù hợp');
    return Future.value();
  }
  var full = false; // One more was asked for than fits.
  return sheet<List<Photo>>(
      c,
      tall: true,
      (c) => StatefulBuilder(
          builder: (c, set) => Column(children: [
                Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 12, 8),
                    child: Row(children: [
                      Expanded(child: Text(max == 1 ? 'Chọn một tấm' : (full ? 'Mỗi lần tối đa $max tấm' : 'Chọn tối đa $max tấm'), style: T.title.copyWith(color: full ? C.red : null))),
                      if (max > 1) FilledButton(onPressed: picked.isEmpty ? null : () => closeRoom(c, picked), child: Text('Thêm ${picked.length}')),
                    ])),
                Expanded(
                    child: GridView.builder(
                        padding: const EdgeInsets.all(4),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: acrossOf(c), mainAxisSpacing: 4, crossAxisSpacing: 4),
                        itemCount: all.length,
                        itemBuilder: (_, i) {
                          final p = all[i], n = picked.indexOf(p);
                          return Press(
                              label: '${p.kind.label} ${i + 1}',
                              selected: n >= 0,
                              onTap: () {
                                if (max == 1) return closeRoom(c, [p]);
                                if (n < 0 && picked.length >= max) {
                                  Feel.tap();
                                  return set(() => full = true);
                                }
                                full = false;
                                set(() => n < 0 ? picked.add(p) : picked.removeAt(n));
                              },
                              child: Stack(fit: StackFit.expand, children: [
                                thumbOf(lib.thumb(p)),
                                if (p.moves) const Positioned(right: 6, bottom: 6, child: Icon(Icons.videocam_rounded, size: 16, color: Colors.white)),
                                if (n >= 0) Container(alignment: Alignment.center, color: const Color(0x88FF3A20), child: Text('${n + 1}', style: T.display.copyWith(color: Colors.white))),
                              ]));
                        })),
              ])));
}
