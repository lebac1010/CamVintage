import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart' hide Text;

import '../../domain/board.dart';
import '../../domain/edit.dart';
import '../../engine/lab.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'editor_model.dart';
import 'editor_panels.dart';
import 'shelf.dart';
import '../words.dart';

enum Bench {
  film('Phim', Icons.camera_roll_outlined),
  light('Chỉnh', Icons.tune_rounded),
  crop('Cắt', Icons.crop_rotate_rounded),
  time('Thời gian', Icons.timer_outlined),
  brush('Cọ', Icons.brush_outlined),
  fx('Hiệu ứng', Icons.blur_on_rounded),
  words('Chữ', Icons.title_rounded),
  frame('Viền', Icons.filter_frames_outlined);

  const Bench(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum BrushMode { dodge, burn, remove }

class EditorRoom extends StatefulWidget implements Booth {
  /// With [film], the picture opens already in that developer.
  const EditorRoom(String this.id, {super.key, this.film}) : media = null, onStep = null;

  /// Edits a layer; pops with the new [Media].
  /// [onStep] hears of every change, in case the phone ends the app before that.
  const EditorRoom.layer(Media this.media, {super.key, this.onStep}) : id = null, film = null;
  final ValueChanged<Media>? onStep;
  final String? id, film;
  final Media? media;
  @override
  State<EditorRoom> createState() => EditorState();
}

class EditorState extends State<EditorRoom> with SingleTickerProviderStateMixin {
  late final EditorModel m = () {
    final lib = context.library, p = widget.id == null ? null : lib.byId(widget.id!)!;
    return EditorModel(lib, p?.id, p?.media ?? widget.media!, p?.when ?? widget.media!.at ?? DateTime.now(), this);
  }();
  Bench bench = Bench.film;
  final view = TransformationController();
  BrushMode brush = BrushMode.dodge;
  double brushSize = .05;
  List<Offset>? _stroke;
  int caption = -1;
  double? ratio;

  /// The chosen shape of the cut, also when the bench is left and found again.
  (String, double?)? shape;
  bool _saving = false, _later = false;
  int _down = 0; // Fingers anywhere on the stage, also beside a narrow picture.

  @override
  void initState() {
    super.initState();
    if (widget.onStep case final f?) m.addListener(() => f(widget.media!.copy(edit: m.edit, clip: m.clip)));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final draft = await m.hasDraft();
      if (!mounted) return;
      if (!draft) {
        return _loadFilm();
      }
      final yes = await ask(context, 'Làm tiếp?', 'Lần trước bạn đang tráng dở tấm này.', 'Làm tiếp');
      if (yes == null) {
        _later = true; // Asked again next time.
        return;
      }
      if (yes) return m.restoreDraft();
      await m.dropDraft();
      if (mounted) _loadFilm();
    });
  }

  void _loadFilm() {
    if (widget.film case final f? when f != m.edit.film) m.commit('Phim', m.edit.copy(film: f, strength: 1));
  }

  @override
  void dispose() {
    m.dispose();
    view.dispose();
    super.dispose();
  }

  void refresh(VoidCallback f) => setState(f);

  Future<void> _leave() async {
    if (m.healing || _saving) return;
    m.pause();
    if (m.dirty && !await sure(context, 'Bỏ thay đổi?', 'Những gì vừa chỉnh sẽ mất.', 'Bỏ')) return;
    if (!_later || !m.fresh) await m.dropDraft(last: true);
    if (mounted) closeRoom(context);
  }

  Future<void> _save({bool copy = false}) async {
    if (_saving || m.healing) return;
    m.pause();
    setState(() => _saving = true);
    final lib = context.library;
    try {
      if (widget.id == null) {
        final size = m.plate == null ? null : Finish.outer(m.edit.content(m.plate!.size), m.edit.frame);
        return closeRoom(context, widget.media!.copy(edit: m.edit, clip: m.clip, aspect: size?.aspectRatio));
      }
      var id = widget.id!;
      if (m.edit.film != null) lib.usedFilm(m.edit.film!);
      copy ? await lib.duplicate(id, edit: m.edit, clip: m.clip) : await lib.commit(id, m.edit, clip: m.clip);
      await m.dropDraft(last: true);
      if (mounted) {
        context.growth.recordEditSaved();
        context.analytics.logEditSaved(mediaKind: m.media.isVideo ? 'video' : 'photo', saveMode: copy ? 'copy' : 'overwrite');
      }
      Feel.clunk();
      if (mounted) closeRoom(context);
    } catch (e) {
      debugPrint('save: $e');
      if (mounted) {
        setState(() => _saving = false);
        say(context, 'Chưa lưu được. Thử lại nhé.');
      }
    }
  }

  void _history() => sheet(
      context,
      (c) => ListenableBuilder(
          listenable: m,
          builder: (c, _) => ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .6),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text('Các bước đã làm', style: T.title)),
                Flexible(
                    child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: m.steps.length,
                        // The newest step on top, in sight however long the list is.
                        itemBuilder: (_, row) {
                          final i = m.steps.length - 1 - row;
                          return ListTile(
                        selected: i == m.at,
                        selectedColor: c.room.primary,
                        enabled: true,
                        leading: Text('$i', style: T.dial.copyWith(fontSize: 18)),
                        title: Text(m.steps[i].label.replaceFirst('~', ''), style: T.strong.copyWith(color: i > m.at ? c.soft : null)),
                        onTap: () => m.jump(i),
                        trailing: i > 0 && i <= m.at && m.droppable(i) ? RoundIcon(Icons.close_rounded, 'Bỏ riêng bước này', () => m.drop(i)) : null);
                        })),
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      TextButton(onPressed: m.at == 0 ? null : () => m.jump(0), child: const Text('Về lúc mở')),
                      const Spacer(),
                      TextButton(
                          onPressed: m.edit.recipe.isEmpty
                              ? null
                              : () {
                                  closeRoom(c);
                                  saveRecipe(context, m.edit);
                                },
                          child: const Text('Lưu công thức')),
                    ])),
              ]))));

  void _menu() {
    final lib = context.library;
    sheet(context, (c) {
      void run(VoidCallback f) {
        closeRoom(c);
        f();
      }

      return Column(mainAxisSize: MainAxisSize.min, children: [
        Act(Icons.content_copy_rounded, 'Chép màu', m.edit.recipe.isEmpty ? null : () => run(() {
              lib.clipboard = m.edit.recipe;
              say(context, 'Đã chép màu');
            })),
        Act(Icons.content_paste_rounded, 'Dán màu', lib.clipboard == null ? null : () => run(() => m.commit('Dán màu', m.edit.withRecipe(lib.clipboard!)))),
        Act(Icons.auto_awesome_motion_outlined, 'Dùng công thức', () => run(() async {
              final r = await pickRecipe(context);
              if (r != null) m.commit('Công thức ${r.name}', m.edit.withRecipe(r.edit));
            })),
        Act(Icons.bookmark_add_outlined, 'Lưu thành công thức', m.edit.recipe.isEmpty ? null : () => run(() => saveRecipe(context, m.edit))),
        if (widget.id != null) Act(Icons.library_add_outlined, 'Lưu thành bản mới', () => run(() => _save(copy: true))),
        Act(Icons.restart_alt_rounded, 'Xóa hết chỉnh sửa', m.edit.isEmpty && (m.clip?.untouched ?? true) ? null : () => run(() => m.commit('Xóa hết chỉnh sửa', Edit.empty, m.clip?.fresh))),
        const SizedBox(height: 8),
      ]);
    });
  }

  // ------------------------------------------------------------------ stage

  bool get _touching => bench == Bench.brush || bench == Bench.crop || (bench == Bench.words && caption >= 0);

  Widget _stage() {
    final pl = m.plate;
    if (m.trouble != null) return Center(child: Padding(padding: const EdgeInsets.all(22), child: Text(m.trouble!, textAlign: TextAlign.center, style: T.body)));
    if (pl == null) return const Center(child: CircularProgressIndicator());
    // The crop bench shows the whole frame with the cut drawn over it.
    final cropping = bench == Bench.crop;
    final e = m.compare ? m.edit.unprinted : (cropping ? m.edit.copy(crop: Edit.empty.crop, frame: Frame.none, captions: const [], stamp: false) : m.edit);
    final outer = Finish.outer(e.content(pl.size), e.frame);
    return Center(
        child: AspectRatio(
            aspectRatio: outer.aspectRatio,
            child: LayoutBuilder(builder: (_, b) {
              final size = b.biggest, inner = Finish.inner(size, e.content(pl.size), e.frame);
              return Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _StagePainter(m, e)))),
                if (cropping) Positioned.fill(child: CropFrame(m, ratio)),
                if (bench == Bench.brush)
                  Positioned.fromRect(
                      rect: inner,
                      child: Listener(
                          behavior: HitTestBehavior.opaque, // Between strokes there is nothing painted here that could be touched.
                          onPointerDown: (d) {
                            setState(() => _stroke = _down == 0 ? [e.toSource(_unit(d.localPosition, inner.size), pl.size)] : null);
                          },
                          onPointerMove: (d) {
                            if (_stroke == null) return;
                            final p = e.toSource(_unit(d.localPosition, inner.size), pl.size);
                            if ((p - _stroke!.last).distance > .004) setState(() => _stroke = [..._stroke!, p]);
                          },
                          onPointerUp: (_) => _lift(),
                          onPointerCancel: (_) => setState(() => _stroke = null),
                          child: CustomPaint(size: Size.infinite, painter: _stroke == null ? null : _StrokePainter(_stroke!, e, pl.size, brushSize, brush, view.value.getMaxScaleOnAxis())))),
                if (bench == Bench.words && !m.compare)
                  Positioned.fromRect(rect: inner, child: CaptionStage(m, caption, (i) => setState(() => caption = i))),
              ]);
            })));
  }

  static Offset _unit(Offset p, Size s) => Offset((p.dx / s.width).clamp(0, 1), (p.dy / s.height).clamp(0, 1));

  Future<void> _lift() async {
    final s = _stroke;
    if (s == null) return;
    setState(() => _stroke = null);
    if (brush == BrushMode.remove) {
      try {
        await m.heal([s], brushSize * .8);
      } catch (e) {
        debugPrint('heal: $e');
        if (mounted) say(context, 'Không xóa được vùng này');
      }
    } else {
      m.commit(brush == BrushMode.burn ? 'Tô tối' : 'Tô sáng', m.edit.copy(strokes: [...m.edit.strokes, Stroke(s, brushSize, brush == BrushMode.burn)]));
    }
  }

  @override
  Widget build(BuildContext context) => booth(Builder(
      builder: (context) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (did, _) => did ? null : _leave(),
          child: Scaffold(
              resizeToAvoidBottomInset: false,
              body: ListenableBuilder(
                  listenable: m,
                  builder: (context, _) => SafeArea(
                          child: Column(children: [
                        SizedBox(
                            height: 56,
                            child: Row(children: [
                              const SizedBox(width: 6),
                              RoundIcon(Icons.close_rounded, 'Đóng', _leave),
                              RoundIcon(Icons.more_horiz_rounded, 'Thêm', _menu),
                              const Spacer(),
                              RoundIcon(Icons.undo_rounded, 'Hoàn tác', m.canUndo ? m.undo : null),
                              RoundIcon(Icons.redo_rounded, 'Làm lại', m.canRedo ? m.redo : null),
                              RoundIcon(Icons.history_rounded, 'Các bước đã làm', _history),
                              const Spacer(),
                              SizedBox(
                                  height: 42,
                                  child: FilledButton(
                                      style: FilledButton.styleFrom(minimumSize: const Size(64, 42), padding: const EdgeInsets.symmetric(horizontal: 18)),
                                      onPressed: _saving || m.plate == null ? null : _save,
                                      child: _saving ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Text('Xong'))),
                              const SizedBox(width: 12),
                            ])),
                        Expanded(
                            child: Stack(children: [
                          Positioned.fill(
                              child: Listener(
                                  // Hears a finger after the picture has: there [_down] still counts the ones before it.
                                  onPointerDown: (_) {
                                    if (++_down > 1 && _stroke != null) setState(() => _stroke = null);
                                  },
                                  onPointerUp: (_) => _down = math.max(0, _down - 1),
                                  onPointerCancel: (_) => _down = math.max(0, _down - 1),
                                  child: GestureDetector(
                                  onLongPressStart: _touching ? null : (_) => m.hold(true),
                                  onLongPressEnd: _touching ? null : (_) => m.hold(false),
                                  onLongPressCancel: _touching ? null : () => m.compare ? m.hold(false) : null, // Any one of these would take the finger from the cut and the words.
                                  onTap: m.isVideo && !_touching ? m.toggle : null,
                                  child: InteractiveViewer(
                                      transformationController: view,
                                      maxScale: 8,
                                      panEnabled: !_touching,
                                      scaleEnabled: bench != Bench.crop && bench != Bench.words,
                                      child: Padding(padding: EdgeInsets.all(bench == Bench.crop ? 22 : 10), child: _stage()))))),
                          if (m.healing)
                            const Positioned.fill(
                                child: ColoredBox(color: Color(0x88000000), child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 16), Text('Đang vá lại nền', style: T.strong)])))),
                          if (m.isVideo && !m.playing && !_touching && bench != Bench.words) const IgnorePointer(child: Center(child: Icon(Icons.play_arrow_rounded, size: 64, color: Color(0xDDFFFFFF), shadows: [Shadow(blurRadius: 20)]))),
                        ])),
                        SizedBox(
                            height: 232,
                            child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                switchInCurve: Curves.easeOutCubic,
                                transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .06), end: Offset.zero).animate(a), child: c)),
                                child: KeyedSubtree(
                                    key: ValueKey(bench),
                                    child: switch (bench) {
                                      Bench.film => FilmPanel(this),
                                      Bench.light => LightPanel(this),
                                      Bench.crop => CropPanel(this),
                                      Bench.time => TimePanel(this),
                                      Bench.brush => BrushPanel(this),
                                      Bench.fx => FxPanel(this),
                                      Bench.words => WordsPanel(this),
                                      Bench.frame => FramePanel(this),
                                    }))),
                        SizedBox(
                            height: 66,
                            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 6), children: [
                              for (final b in Bench.values)
                                if (b != Bench.time || m.isVideo)
                                  Press(
                                      label: b.label,
                                      selected: bench == b,
                                      onTap: () => setState(() {
                                            bench = b;
                                            if (b == Bench.crop) view.value = Matrix4.identity();
                                            if (b == Bench.crop || b == Bench.brush || b == Bench.words) m.pause(); // There a tap does not stop it.
                                          }),
                                      child: SizedBox(
                                          width: 74,
                                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                            Icon(b.icon, size: 22, color: bench == b ? C.red : context.soft),
                                            const SizedBox(height: 5),
                                            Text(b.label, style: T.label.copyWith(fontSize: 12.5, color: bench == b ? context.fg : context.soft)),
                                          ]))),
                            ])),
                      ])))))));
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.m, this.e) : super(repaint: m);
  final EditorModel m;
  final Edit e;
  @override
  void paint(Canvas c, Size s) {
    if (m.plate == null) return;
    Finish.paint(c, s, m.plate!, e, m.shader, mask: m.compare ? null : m.mask, date: m.taken, time: m.isVideo ? m.t : 0);
  }

  @override
  bool shouldRepaint(_StagePainter o) => true;
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.pts, this.e, this.src, this.size, this.mode, this.zoom);
  final List<Offset> pts;
  final Edit e;
  final Size src;
  final double size, zoom;
  final BrushMode mode;
  @override
  void paint(Canvas c, Size s) {
    // Straight-frame approximation is enough for a hint under the finger.
    final f = e.framed(src), k = s.width / (f.width * e.crop.width);
    final path = Path();
    var first = true;
    for (final p in pts) {
      final o = _back(p, s);
      first ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      if (first) path.lineTo(o.dx + .1, o.dy);
      first = false;
    }
    c.clipRect(Offset.zero & s);
    c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = size * f.shortestSide * k * 1.6
          ..color = switch (mode) { BrushMode.dodge => const Color(0x66FFFFFF), BrushMode.burn => const Color(0x77000000), BrushMode.remove => const Color(0x99FF3A20) });
  }

  /// Inverts toSource by a few steps of fixed-point iteration.
  Offset _back(Offset p, Size s) {
    var q = const Offset(.5, .5);
    for (var i = 0; i < 12; i++) {
      const h = .001;
      final a = e.toSource(q, src), x = e.toSource(q + const Offset(h, 0), src), y = e.toSource(q + const Offset(0, h), src);
      final j11 = (x.dx - a.dx) / h, j21 = (x.dy - a.dy) / h, j12 = (y.dx - a.dx) / h, j22 = (y.dy - a.dy) / h;
      final det = j11 * j22 - j12 * j21, d = p - a;
      if (det.abs() < 1e-6) break;
      q += Offset((d.dx * j22 - d.dy * j12) / det, (d.dy * j11 - d.dx * j21) / det);
    }
    return Offset(q.dx * s.width, q.dy * s.height);
  }

  @override
  bool shouldRepaint(_StrokePainter o) => true;
}

/// Drag corners or edges; the shape stays locked when a ratio is chosen.
class CropFrame extends StatefulWidget {
  const CropFrame(this.m, this.ratio, {super.key});
  final EditorModel m;
  final double? ratio;
  @override
  State<CropFrame> createState() => _CropFrameState();
}

class _CropFrameState extends State<CropFrame> {
  Offset _grip = Offset.zero; // -1..1 on each axis; zero moves the whole box
  bool _on = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final s = b.biggest, m = widget.m, c = m.edit.crop;
        final r = Rect.fromLTWH(c.left * s.width, c.top * s.height, c.width * s.width, c.height * s.height);
        return Semantics(
            label: tr('Khung cắt'),
            child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down, // The side is chosen where the finger landed, not where it got to.
                onPanStart: (d) {
                  final p = d.localPosition;
                  // On a small box the sides leave the middle free, so it can still be moved.
                  double g(double v, double a, double b) {
                    final near = math.min(34, (b - a) / 3), x = (v - a).abs(), y = (v - b).abs();
                    final out = v < a || v > b;
                    return math.min(x, y) >= (out ? 34 : near) ? 0 : (x <= y ? -1 : 1);
                  }

                  _grip = Offset(g(p.dx, r.left, r.right), g(p.dy, r.top, r.bottom));
                  if (widget.ratio != null && (_grip.dx == 0) != (_grip.dy == 0)) _grip = Offset(_grip.dx == 0 ? 1 : _grip.dx, _grip.dy == 0 ? 1 : _grip.dy);
                  setState(() => _on = true);
                },
                onPanUpdate: (d) {
                  final c = m.edit.crop, dx = d.delta.dx / s.width, dy = d.delta.dy / s.height;
                  var l = c.left, t = c.top, rr = c.right, bb = c.bottom;
                  const min = .08;
                  if (_grip == Offset.zero) {
                    final x = dx.clamp(-l, 1 - rr), y = dy.clamp(-t, 1 - bb);
                    m.live(m.edit.copy(crop: Rect.fromLTRB(l + x, t + y, rr + x, bb + y)));
                    return;
                  }
                  if (_grip.dx < 0) l = (l + dx).clamp(0, math.max(0, rr - min));
                  if (_grip.dx > 0) rr = (rr + dx).clamp(math.min(1, l + min), 1);
                  if (_grip.dy < 0) t = (t + dy).clamp(0, math.max(0, bb - min));
                  if (_grip.dy > 0) bb = (bb + dy).clamp(math.min(1, t + min), 1);
                  if (widget.ratio case final q?) {
                    // Keep the shape: width leads, height follows, then shrink if it would leave the frame.
                    final k = s.width / s.height / q; // height per unit of width, in unit space
                    var w = rr - l;
                    final room = _grip.dy < 0 ? bb : 1 - t;
                    if (w * k > room) w = room / k;
                    if (_grip.dx < 0) {
                      l = rr - w;
                    } else {
                      rr = l + w;
                    }
                    if (_grip.dy < 0) {
                      t = bb - w * k;
                    } else {
                      bb = t + w * k;
                    }
                  }
                  m.live(m.edit.copy(crop: Rect.fromLTRB(l, t, rr, bb)));
                },
                onPanEnd: (_) {
                  setState(() => _on = false);
                  m.commit('Cắt khung');
                },
                child: CustomPaint(size: Size.infinite, painter: _CropPainter(r, _on))));
      });
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.r, this.on);
  final Rect r;
  final bool on;
  @override
  void paint(Canvas c, Size s) {
    c.drawPath(Path()..fillType = PathFillType.evenOdd..addRect(Offset.zero & s)..addRect(r), Paint()..color = on ? const Color(0x99000000) : const Color(0xCC101010));
    final thin = Paint()..color = const Color(0x88FFFFFF)..strokeWidth = .8;
    if (on) {
      for (var i = 1; i < 3; i++) {
        c.drawLine(Offset(r.left + r.width * i / 3, r.top), Offset(r.left + r.width * i / 3, r.bottom), thin);
        c.drawLine(Offset(r.left, r.top + r.height * i / 3), Offset(r.right, r.top + r.height * i / 3), thin);
      }
    }
    c.drawRect(r, Paint()..style = PaintingStyle.stroke..color = Colors.white..strokeWidth = 1.2);
    final p = Paint()..color = Colors.white..strokeWidth = 4..strokeCap = StrokeCap.square;
    const k = 18.0;
    for (final (o, x, y) in [(r.topLeft, 1, 1), (r.topRight, -1, 1), (r.bottomLeft, 1, -1), (r.bottomRight, -1, -1)]) {
      c.drawLine(o, o + Offset(k * x, 0), p);
      c.drawLine(o, o + Offset(0, k * y), p);
    }
  }

  @override
  bool shouldRepaint(_CropPainter o) => o.r != r || o.on != on;
}

/// Words are dragged with one finger, scaled and turned with two.
class CaptionStage extends StatefulWidget {
  const CaptionStage(this.m, this.selected, this.onSelect, {super.key});
  final EditorModel m;
  final int selected;
  final ValueChanged<int> onSelect;
  @override
  State<CaptionStage> createState() => _CaptionStageState();
}

class _CaptionStageState extends State<CaptionStage> {
  Caption? _from;
  int _index = -1; // The one under the finger; [selected] only follows with the next frame.
  Offset _start = Offset.zero;
  Offset? _down; // Where the finger landed: a drag is only known some way further on.

  int _hit(Offset p, Size s) {
    final l = widget.m.edit.captions;
    for (var i = l.length - 1; i >= 0; i--) {
      final z = Finish.captionSize(s, l[i]);
      final d = p - Offset(l[i].pos.dx * s.width, l[i].pos.dy * s.height);
      final a = -l[i].angle, q = Offset(d.dx * math.cos(a) - d.dy * math.sin(a), d.dx * math.sin(a) + d.dy * math.cos(a));
      if (q.dx.abs() < z.width / 2 + 16 && q.dy.abs() < z.height / 2 + 16) return i;
    }
    return -1;
  }

  void _put(Caption c) {
    final l = [...widget.m.edit.captions];
    l[_index] = c;
    widget.m.live(widget.m.edit.copy(captions: l));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final s = b.biggest, l = widget.m.edit.captions, i = widget.selected;
        return Listener(
            onPointerDown: (d) => _down = _from == null ? d.localPosition : null,
            child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => widget.onSelect(_hit(d.localPosition, s)),
            onScaleStart: (d) {
              final h = _hit(d.pointerCount == 1 ? _down ?? d.localFocalPoint : d.localFocalPoint, s);
              _down = null;
              if (h >= 0 && h != i) widget.onSelect(h);
              final k = h >= 0 ? h : i;
              _index = k;
              _from = k >= 0 && k < l.length ? l[k] : null;
              _start = d.localFocalPoint;
            },
            onScaleUpdate: (d) {
              final f = _from;
              if (f == null || _index >= widget.m.edit.captions.length) return;
              final g = d.localFocalPoint - _start;
              var p = Offset((f.pos.dx + g.dx / s.width).clamp(0, 1), (f.pos.dy + g.dy / s.height).clamp(0, 1));
              if ((p.dx - .5).abs() < .015) p = Offset(.5, p.dy);
              if ((p.dy - .5).abs() < .015) p = Offset(p.dx, .5);
              var a = f.angle + d.rotation;
              if (a.abs() < .04) a = 0;
              _put(f.copy(pos: p, size: (f.size * d.scale).clamp(.02, .6), angle: a));
            },
            onScaleEnd: (_) {
              _from = null;
              widget.m.commit('Đặt chữ');
            },
            child: CustomPaint(size: Size.infinite, painter: i >= 0 && i < l.length ? _Pick(l[i]) : null)));
      });
}

class _Pick extends CustomPainter {
  _Pick(this.t);
  final Caption t;
  @override
  void paint(Canvas c, Size s) {
    final z = Finish.captionSize(s, t);
    c.save();
    c.translate(t.pos.dx * s.width, t.pos.dy * s.height);
    c.rotate(t.angle);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: z.width + 18, height: z.height + 12), const Radius.circular(4)), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = C.red);
    c.restore();
  }

  @override
  bool shouldRepaint(_Pick o) => true;
}
