import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:flutter/material.dart' hide Text;

import '../../data/library.dart';
import '../../domain/board.dart';
import '../../domain/edit.dart';
import '../../engine/lab.dart';
import '../../engine/reel.dart';
import '../player.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'board_room.dart';
import 'editor.dart';
import 'export.dart';
import 'publish.dart';
import 'shelf.dart';
import '../words.dart';

/// One picture at a time in neutral light. Swipe for the next; hold to see the untouched original.
class Viewer extends StatefulWidget implements Booth {
  const Viewer({super.key, required this.ids, required this.start});
  final List<String> ids;
  final String start;
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late int _i = widget.ids.indexOf(widget.start).clamp(0, widget.ids.length - 1);
  late final _pages = PageController(initialPage: _i);
  bool _zoomed = false;
  int? _rev;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// The same board for the same picture: a heart must not stop the film that is running.
  (String, Board)? _shown;
  Board _reel(Photo p) {
    final key = '${p.id}${p.rev}';
    if (_shown?.$1 != key) _shown = (key, boardOf(p.media));
    return _shown!.$2;
  }

  Future<void> _more(Photo p) async {
    final lib = context.library;
    await sheet(context, (c) {
      void run(VoidCallback f) {
        closeRoom(c);
        f();
      }

      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (!p.isBoard) ...[
          Act(Icons.content_copy_rounded, 'Chép màu', p.edit.recipe.isEmpty ? null : () => run(() {
                lib.clipboard = p.edit.recipe;
                say(context, 'Đã chép màu');
              })),
          Act(Icons.content_paste_rounded, 'Dán màu', lib.clipboard == null ? null : () => run(() => attempt(context, () => lib.commit(p.id, p.edit.withRecipe(lib.clipboard!))))),
          Act(Icons.auto_awesome_motion_outlined, 'Lưu thành công thức', p.edit.recipe.isEmpty ? null : () => run(() => saveRecipe(context, p.edit))),
          Act(Icons.restart_alt_rounded, 'Trả về ảnh gốc', !p.edited ? null : () => run(() async {
                if (await sure(context, 'Bỏ mọi chỉnh sửa?', 'Tấm này sẽ trở lại như lúc mới chụp.', 'Bỏ hết') && mounted) await attempt(context, () => lib.commit(p.id, Edit.empty, clip: p.clip?.fresh));
              })),
        ],
        Act(Icons.copy_all_rounded, 'Nhân bản', () => run(() async {
              if (await attempt(context, () => lib.duplicate(p.id)) && mounted) say(context, 'Đã thêm một bản lên bàn soi');
            })),
        Act(Icons.info_outline_rounded, 'Thông tin', () => run(() => _info(p))),
        Act(Icons.delete_outline_rounded, 'Xóa', () => run(() async {
              if (!await sure(context, 'Xóa tấm này?', 'Ảnh gốc và chỉnh sửa trong RetroReel sẽ mất.', 'Xóa')) return;
              if (!mounted || !await attempt(context, () => lib.remove([p.id]))) return;
              if (mounted) closeRoom(context);
            }), danger: true),
        const SizedBox(height: 8),
      ]);
    });
  }

  String when(DateTime d) {
    final l = MaterialLocalizations.of(context);
    return '${l.formatCompactDate(d)}, ${l.formatTimeOfDay(TimeOfDay.fromDateTime(d), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
  }

  void _info(Photo p) => sheet(
      context,
      (c) => Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.kind.label, style: T.title),
            const SizedBox(height: 10),
            for (final (k, v) in [
              if (p.shot case final d? when p.taken.difference(d).inMinutes.abs() > 1) ('Chụp lúc', when(d)),
              ('Thêm vào', when(p.taken)),
              if (p.edit.stock != null) ('Phim', '${p.edit.stock!.name}, ISO ${p.edit.stock!.iso}'),
              if (p.moves) ('Độ dài', '${dec(p.seconds)} giây'),
              if (p.place != null) ('Vị trí', '${p.place!.$1.toStringAsFixed(3)}, ${p.place!.$2.toStringAsFixed(3)}'),
              ('Mạng xã hội', p.posted ? 'Đã gửi đi' : 'Chưa gửi'),
            ])
              Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [SizedBox(width: 110, child: Text(k, style: T.label.copyWith(color: c.soft))), Expanded(child: Text(v, style: T.strong))])),
          ])));

  @override
  Widget build(BuildContext context) {
    final lib = context.library;
    return booth(Builder(
        builder: (context) => Scaffold(
            body: ListenableBuilder(
                listenable: lib,
                builder: (context, _) {
                  final p = lib.byId(widget.ids[_i]);
                  if (p?.rev != _rev) _zoomed = false; // A new print lies flat, whatever the old one was zoomed to.
                  _rev = p?.rev;
                  return SafeArea(
                      child: Column(children: [
                    Row(children: [
                      const SizedBox(width: 8),
                      RoundIcon(Icons.arrow_back_rounded, 'Quay lại', () => closeRoom(context)),
                      const Spacer(),
                      if (p != null) ...[
                        RoundIcon(p.loved ? Icons.favorite_rounded : Icons.favorite_border_rounded, 'Yêu thích', () => lib.love(p.id), on: p.loved),
                        const SizedBox(width: 4),
                        RoundIcon(Icons.more_horiz_rounded, 'Thêm', () => _more(p)),
                      ],
                      const SizedBox(width: 8),
                    ]),
                    Expanded(
                        child: PageView.builder(
                            controller: _pages,
                            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                            itemCount: widget.ids.length,
                            onPageChanged: (i) => setState(() {
                                  _i = i;
                                  _zoomed = false;
                                }),
                            itemBuilder: (_, i) {
                              final p = lib.byId(widget.ids[i]);
                              if (p == null) return const Center(child: Text('Tấm này đã bị xóa', style: T.body));
                              return Center(
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      child: p.moves
                                          ? (i == _i ? ReelView(key: ValueKey('${p.id}${p.rev}'), board: p.board ?? _reel(p), pathOf: lib.pathOf) : AspectRatio(aspectRatio: p.aspect, child: thumbOf(lib.thumb(p))))
                                          : Still(key: ValueKey('${p.id}${p.rev}'), p, onZoom: (z) => z != _zoomed ? setState(() => _zoomed = z) : null)));
                            })),
                    if (p != null)
                      Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 14),
                          child: Row(children: [
                            Expanded(
                                child: FilledButton(
                                    onPressed: () => Navigator.push(context, Lift(p.isBoard ? BoardRoom(board: p.board!, id: p.id) : EditorRoom(p.id))), child: Text(p.isBoard ? 'Dựng tiếp' : 'Tráng màu'))),
                            const SizedBox(width: 10),
                            RoundIcon(Icons.ios_share_rounded, 'Xuất hoặc chia sẻ', () => exportSheet(context, [p])),
                            RoundIcon(Icons.send_rounded, 'Đăng lên mạng xã hội', () => publish(context, [p])),
                          ])),
                  ]));
                }))));
  }
}

class Still extends StatefulWidget {
  const Still(this.p, {super.key, required this.onZoom});
  final Photo p;
  final ValueChanged<bool> onZoom;
  @override
  State<Still> createState() => _StillState();
}

class _StillState extends State<Still> {
  final _view = TransformationController();
  ui.Image? _im, _raw;
  bool _held = false, _failed = false, _near = false;

  @override
  void initState() {
    super.initState();
    _view.addListener(() {
      final near = _view.value.getMaxScaleOnAxis() > 1.02;
      if (near != _near) setState(() => _near = near);
      widget.onZoom(near);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final im = await context.library.still(widget.p, side: 1600);
      if (!mounted) return im.dispose();
      setState(() => _im = im);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _hold(bool on) async {
    if (widget.p.isBoard) return;
    setState(() => _held = on);
    if (!on || _raw != null) return;
    try {
      final pl = await Lab.I.open(context.library.pathOf(widget.p.file), longSide: 1400);
      pl.blur.dispose();
      if (!mounted || _raw != null) return pl.image.dispose();
      setState(() => _raw = pl.image);
    } catch (e) {
      debugPrint('raw: $e');
    }
  }

  @override
  void dispose() {
    _view.dispose();
    _im?.dispose();
    _raw?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _failed
      ? const Text('Không mở được tấm này', style: T.body)
      : Semantics(
          image: true,
          label: tr('Ảnh. Nhấn giữ để xem ảnh gốc'),
          child: GestureDetector(
              onLongPressStart: (_) => _hold(true),
              onLongPressEnd: (_) => _hold(false),
              onDoubleTapDown: (d) => _view.value = _view.value.getMaxScaleOnAxis() > 1.02
                  ? Matrix4.identity()
                  : (Matrix4.identity()
                    ..translateByDouble(-d.localPosition.dx * 1.5, -d.localPosition.dy * 1.5, 0, 1)
                    ..scaleByDouble(2.5, 2.5, 1, 1)),
              onDoubleTap: () {},
              // Until it is zoomed there is nothing to move: one finger, however quick, turns the page. Two still zoom.
              child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(gestureSettings: _near ? null : const DeviceGestureSettings(touchSlop: 1e4)),
                  child: InteractiveViewer(
                      transformationController: _view,
                      maxScale: 6,
                      child: _held && _raw != null
                          ? RawImage(image: _raw, fit: BoxFit.contain)
                          : AspectRatio(aspectRatio: widget.p.aspect, child: _im == null ? thumbOf(context.library.thumb(widget.p)) : RawImage(image: _im, fit: BoxFit.contain))))));
}
