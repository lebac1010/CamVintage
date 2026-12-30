import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import '../../data/library.dart';
import '../../domain/edit.dart';
import '../../domain/film.dart';
import '../../engine/lab.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/ad_slot.dart';
import '../widgets/parts.dart';
import 'board_room.dart';
import 'camera.dart';
import 'editor.dart';
import 'editor_panels.dart';
import '../words.dart';

/// The person's own order and hidden families, applied to every film list.
List<Film> orderedFilms(Prefs p) {
  final order = p.filmOrder, l = [for (final f in films) if (!p.hiddenFamilies.contains(f.family.name)) f];
  if (order.isEmpty) return l;
  int at(Film f) {
    final i = order.indexOf(f.id);
    return i < 0 ? order.length + films.indexOf(f) : i;
  }

  return l..sort((a, b) => at(a).compareTo(at(b)));
}

/// The film shelf: load the camera, read about a stock, keep recipes.
class Shelf extends StatefulWidget {
  const Shelf({super.key, this.visible = true});
  final bool visible;
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  Object _group = 'all';

  @override
  Widget build(BuildContext context) {
    final lib = context.library;
    return ListenableBuilder(
        listenable: lib,
        builder: (context, _) {
          final all = orderedFilms(lib.prefs);
          if (_group case Family g when lib.prefs.hiddenFamilies.contains(g.name)) _group = 'all'; // Put away meanwhile.
          final list = switch (_group) {
            'loved' => [for (final f in all) if (lib.prefs.lovedFilms.contains(f.id)) f],
            Family g => [for (final f in all) if (f.family == g) f],
            _ => all,
          };
          final now = list.where((f) => f.id == Film.baseOf(lib.prefs.film)).firstOrNull ?? list.firstOrNull;
          return SafeArea(
              bottom: false,
              child: ListView(padding: const EdgeInsets.only(bottom: 130), children: [
                Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 8, 0),
                    child: Row(children: [
                      const Expanded(child: Text('Kệ phim', style: T.display)),
                      RoundIcon(Icons.swap_vert_rounded, 'Sắp xếp kệ phim', () => Navigator.push(context, Lift(const Organise()))),
                    ])),
                const SizedBox(height: 6),
                Chips<Object>(
                    items: ['all', 'loved', ...Family.values.where((f) => !lib.prefs.hiddenFamilies.contains(f.name))],
                    value: _group,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    label: (g) => g == 'all' ? 'Tất cả' : (g == 'loved' ? 'Yêu thích' : (g as Family).label),
                    onTap: (g) => setState(() => _group = g)),
                if (now == null)
                  const Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 40, 40, 60), child: Text('Chưa có phim yêu thích. Mở một cuộn rồi chạm vào trái tim.', style: T.body))
                else ...[
                  SizedBox(
                      height: 300,
                      child: FilmRack(
                          key: ValueKey('$_group${lib.prefs.filmOrder.length}'),
                          films: list,
                          selected: now.id,
                          pull: .55,
                          fraction: .62,
                          onSelect: (f) {
                            lib.prefs.film = f!.id;
                            lib.touch();
                          },
                          onTapSelected: () async {
                            await Navigator.push(context, Lift(FilmPage(now)));
                            if (context.mounted) context.growth.maybeShowBrowseInterstitial();
                          })),
                  Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 0),
                      child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          layoutBuilder: (c, p) => Stack(alignment: AlignmentDirectional.topStart, children: [...p, ?c]),
                          child: Column(key: ValueKey(now.id), crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(now.name, style: T.title.copyWith(fontSize: 32)), const SizedBox(height: 6),
                            Text('ISO ${now.iso}, ${now.family.label.toLowerCase()}. ${now.note}', style: T.body),
                          ]))),
                  Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 20, 0),
                      child: Row(children: [
                        Expanded(
                            child: FilledButton(
                                onPressed: () {
                                  Feel.clunk();
                                  // A filtered shelf can show another film than the one loaded.
                                  if (Film.baseOf(lib.prefs.film) != now.id) lib.prefs.film = now.id;
                                  lib.touch();
                                  Navigator.push(context, Lift(const CameraRoom()));
                                },
                                child: const Text('Lắp vào máy'))),
                        const SizedBox(width: 10),
                        OutlinedButton(onPressed: () => Navigator.push(context, Lift(FilmPage(now))), child: const Text('Xem mẫu')),
                      ])),
                ],
                const SizedBox(height: 34),
                Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 8, 4),
                    child: Row(children: [
                      const Expanded(child: Text('Sổ công thức', style: T.title)),
                      if (lib.recipes.isNotEmpty) RoundIcon(Icons.edit_note_rounded, 'Quản lý công thức', () => Navigator.push(context, Lift(const RecipeBook()))),
                    ])),
                if (lib.recipes.isEmpty)
                  Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 40, 0), child: Text('Khi pha được một màu ưng ý, lưu nó thành công thức để dùng lại cho cả loạt ảnh.', style: T.body.copyWith(color: context.soft)))
                else
                  for (final r in lib.recipes)
                    RecipeRow(r, onTap: () async {
                      await Navigator.push(context, Lift(const RecipeBook()));
                      if (context.mounted) context.growth.maybeShowBrowseInterstitial();
                    }),
                ShelfAdSlot(visible: widget.visible),
              ]));
        });
  }
}

class RecipeRow extends StatelessWidget {
  const RecipeRow(this.r, {super.key, this.onTap, this.trailing});
  final Recipe r;
  final VoidCallback? onTap;
  final Widget? trailing;
  static String describe(Edit e) => [
        if (e.stock != null) 'Phim ${e.stock!.title}',
        if (e.values.isNotEmpty) '${e.values.length} chỉnh tay',
        if (e.hsl.isNotEmpty) 'màu riêng',
        if (e.fx != Fx.none) e.fx.label,
        if (e.leak != Leak.none) e.leak.label,
        if (e.frame != Frame.none) e.frame.label,
      ].join(', ');
  @override
  Widget build(BuildContext context) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: Container(width: 34, height: 44, decoration: BoxDecoration(color: Color(r.color), borderRadius: BorderRadius.circular(5))),
      title: Text(r.name, typed: true, style: T.strong),
      subtitle: Text(describe(r.edit), style: T.label.copyWith(color: context.soft, fontWeight: FontWeight.w400)),
      trailing: trailing,
      onTap: onTap);
}

/// About one stock: its sample prints, and who shot with it.
class FilmPage extends StatefulWidget {
  const FilmPage(this.film, {super.key});
  final Film film;
  @override
  State<FilmPage> createState() => _FilmPageState();
}

class _FilmPageState extends State<FilmPage> {
  double _spin = 0;
  late Soak _soak = widget.film.soak;
  Plate? _plate;
  bool _asked = false;

  /// The newest picture serves as the sample, so every bath is judged on something the person knows.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    final lib = context.library, last = lib.photos.where((p) => p.kind == Kind.photo).firstOrNull;
    if (last == null) return;
    Lab.I.open(lib.sourceOf(last), longSide: 1200).then((p) => mounted ? setState(() => _plate = p) : p.dispose()).catchError((_) {});
  }

  @override
  void dispose() {
    _plate?.dispose();
    super.dispose();
  }

  static Rect _middle(Size s, double ratio) {
    final w = math.min(1.0, ratio / s.aspectRatio), h = math.min(1.0, s.aspectRatio / ratio);
    return Rect.fromLTWH((1 - w) / 2, (1 - h) / 2, w, h);
  }

  @override
  Widget build(BuildContext context) {
    final f = Film.byId(widget.film.base)!, dipped = f.dip(_soak), lib = context.library;
    return Theme(
        data: hienTheme(),
        child: Scaffold(
            body: Tray(
                light: .8,
                child: ListenableBuilder(
                    listenable: lib,
                    builder: (context, _) {
                      final window = MediaQuery.sizeOf(context), across = acrossOf(context);
                      // Edge to edge, yet never so tall on a wide screen that the buttons below are lost.
                      final sample = math.max(3 / 2, window.width / (window.height * .6));
                      final loved = lib.prefs.lovedFilms.contains(f.id);
                      final mine = [for (final p in lib.photos) if (p.edit.stock?.base == f.id) p];
                      return CustomScrollView(slivers: [
                        SliverToBoxAdapter(
                            child: SafeArea(
                                bottom: false,
                                child: Row(children: [
                                  const SizedBox(width: 8),
                                  RoundIcon(Icons.arrow_back_rounded, 'Quay lại', () => closeRoom(context)),
                                  const Spacer(),
                                  RoundIcon(loved ? Icons.favorite_rounded : Icons.favorite_border_rounded, 'Yêu thích phim này', () {
                                    lib.prefs.lovedFilms = loved ? [for (final x in lib.prefs.lovedFilms) if (x != f.id) x] : [...lib.prefs.lovedFilms, f.id];
                                    lib.touch();
                                  }, on: loved),
                                  const SizedBox(width: 12),
                                ]))),
                        SliverToBoxAdapter(
                            child: GestureDetector(
                                onHorizontalDragUpdate: (d) => setState(() => _spin += d.delta.dx * .012),
                                child: Semantics(label: tr('Cuộn phim ${f.name}, vuốt để xoay'), child: SizedBox(height: 340, child: Canister(f, yaw: _spin - .2, pull: .8))))),
                        SliverToBoxAdapter(
                            child: Sides(Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 22),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(f.name, style: T.display),
                                  const SizedBox(height: 8),
                                  Text('${f.note} ISO ${f.iso}, hợp với ${f.family.label.toLowerCase()}.', style: T.body.copyWith(fontSize: 17)),
                                  const SizedBox(height: 18),
                                  const Text('Cách tráng', style: T.strong),
                                ])))),
                        SliverToBoxAdapter(child: Sides(Chips<Soak>(items: Soak.values, value: _soak, padding: const EdgeInsets.symmetric(horizontal: 20), label: (s) => s.label, onTap: (s) => setState(() => _soak = s)))),
                        if (_plate case final p?)
                          SliverToBoxAdapter(
                              child: Semantics(
                                  label: tr('Ảnh mẫu ${dipped.title}'),
                                  child: AspectRatio(aspectRatio: sample, child: ProofView(p, Edit(film: dipped.id, crop: _middle(p.size, sample)))))),
                        SliverToBoxAdapter(
                            child: Sides(Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 22),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('${dipped.soak.note} ISO ${dipped.iso}.', style: T.body),
                                  const SizedBox(height: 14),
                                  FilledButton(
                                      onPressed: () {
                                        lib.prefs.film = dipped.id;
                                        lib.touch();
                                        Feel.clunk();
                                        Navigator.push(context, Lift(const CameraRoom()));
                                      },
                                      child: const Text('Lắp vào máy')),
                                  const SizedBox(height: 10),
                                  OutlinedButton(
                                      onPressed: () async {
                                        final p = await pickPhotos(context, movie: true);
                                        if (p != null && p.isNotEmpty && context.mounted) await Navigator.push(context, Lift(EditorRoom(p.first.id, film: dipped.id)));
                                      },
                                      child: const Text('Tráng một tấm bằng cuộn này')),
                                ])))),
                        if (mine.isNotEmpty) ...[
                          const SliverToBoxAdapter(child: Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 8, 20, 10), child: Text('Ảnh bạn tráng bằng cuộn này', style: T.strong))),
                          SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              sliver: SliverGrid.count(crossAxisCount: across, mainAxisSpacing: 4, crossAxisSpacing: 4, children: [for (final p in mine.take(across * 3)) thumbOf(lib.thumb(p))])),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 60)),
                      ]);
                    }))));
  }
}

class Organise extends StatelessWidget {
  const Organise({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.library;
    return Scaffold(
        appBar: Bar('Sắp xếp', actions: [
          TextButton(
              onPressed: () {
                lib.prefs
                  ..filmOrder = []
                  ..toolOrder = []
                  ..hiddenFamilies = [];
                lib.touch();
              },
              child: const Text('Đặt lại')),
          const SizedBox(width: 8),
        ]),
        body: Sides(ListenableBuilder(
            listenable: lib,
            builder: (context, _) {
              final list = orderedFilms(lib.prefs), tools = orderedTools(lib.prefs);
              return CustomScrollView(slivers: [
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 4, 20, 6), child: Text('Nhóm hiện trên kệ', style: T.strong))),
                SliverList.list(children: [
                  for (final g in Family.values)
                    SwitchListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                        title: Text(g.label, style: T.strong.copyWith(fontWeight: FontWeight.w500)),
                        value: !lib.prefs.hiddenFamilies.contains(g.name),
                        onChanged: (v) {
                          final next = [for (final x in lib.prefs.hiddenFamilies) if (x != g.name) x, if (!v) g.name];
                          if (next.length == Family.values.length) return say(context, 'Cần giữ lại ít nhất một nhóm');
                          lib.prefs.hiddenFamilies = next;
                          lib.touch();
                        }),
                ]),
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 20, 20, 6), child: Text('Thứ tự phim, giữ và kéo để đổi', style: T.strong))),
                SliverReorderableList(
                    itemCount: list.length,
                    onReorderItem: (a, b) {
                      final l = [for (final f in list) f.id];
                      l.insert(b, l.removeAt(a));
                      lib.prefs.filmOrder = l;
                      lib.touch();
                    },
                    itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                        key: ValueKey(list[i].id),
                        index: i,
                        child: Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                                leading: Container(width: 26, height: 36, decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [.6, .6], colors: [list[i].a, list[i].b]))),
                                title: Text(list[i].name, style: T.strong),
                                trailing: ReorderableDragStartListener(index: i, child: Icon(Icons.drag_handle_rounded, color: context.soft)))))),
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 24, 20, 6), child: Text('Thứ tự công cụ chỉnh', style: T.strong))),
                SliverReorderableList(
                    itemCount: tools.length,
                    onReorderItem: (a, b) {
                      final l = [for (final t in tools) toolId(t)];
                      l.insert(b, l.removeAt(a));
                      lib.prefs.toolOrder = l;
                      lib.touch();
                    },
                    itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                        key: ValueKey(toolId(tools[i])),
                        index: i,
                        child: Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                                leading: SizedBox(width: 26, child: Icon(toolIcon(tools[i]))),
                                title: Text(toolLabel(tools[i]), style: T.strong),
                                trailing: ReorderableDragStartListener(index: i, child: Icon(Icons.drag_handle_rounded, color: context.soft)))))),
                const SliverToBoxAdapter(child: SizedBox(height: 40)),
              ]);
            })));
  }
}

const recipeColors = [0xFFE53A2A, 0xFFF08A2C, 0xFFE9C83A, 0xFF4DAA57, 0xFF2C7BE0, 0xFF8E4BD0, 0xFFE86AA0, 0xFF8A7B6E];

Future<void> saveRecipe(BuildContext c, Edit e, {Recipe? old}) async {
  final lib = c.library;
  final name = TextEditingController(text: tr(old?.name ?? e.stock?.name ?? ''));
  var color = old?.color ?? recipeColors[lib.recipes.length % recipeColors.length];
  final ok = await sheet<bool>(
      c,
      (c) => StatefulBuilder(
          builder: (c, set) => Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 20),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(old == null ? 'Lưu công thức' : 'Sửa công thức', style: T.title),
                const SizedBox(height: 6),
                Text(RecipeRow.describe(e.recipe), style: T.body.copyWith(color: c.soft)),
                const SizedBox(height: 14),
                TextField(controller: name, autofocus: true, maxLength: 40, decoration: InputDecoration(labelText: tr('Tên công thức'))),
                Swatches(recipeColors, color, (v) => set(() => color = v)),
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => closeRoom(c, true), child: const Text('Lưu'))),
              ]))));
  if (ok != true) return;
  final r = Recipe(name.text.trim().isEmpty ? 'Công thức ${lib.recipes.length + 1}' : name.text.trim(), e.recipe, color);
  old == null ? lib.addRecipe(r) : lib.replaceRecipe(old, r);
  if (c.mounted) say(c, 'Đã ghi vào sổ công thức');
}

class Swatches extends StatelessWidget {
  const Swatches(this.colors, this.value, this.onTap, {super.key});
  final List<int> colors;
  final int value;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
      height: 48,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (var i = 0; i < colors.length; i++)
          Press(
              label: 'Màu ${i + 1}',
              selected: colors[i] == value,
              onTap: () => onTap(colors[i]),
              child: SizedBox(
                  width: 46,
                  child: Center(
                      child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: colors[i] == value ? 36 : 28,
                          height: colors[i] == value ? 36 : 28,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: Color(colors[i]), border: Border.all(color: context.fg.withValues(alpha: colors[i] == value ? 1 : .25), width: colors[i] == value ? 2.5 : 1)))))),
      ]));
}

class RecipeBook extends StatelessWidget {
  const RecipeBook({super.key});
  @override
  Widget build(BuildContext context) {
    final lib = context.library;
    return Scaffold(
        appBar: const Bar('Sổ công thức'),
        body: Sides(ListenableBuilder(
            listenable: lib,
            builder: (context, _) => lib.recipes.isEmpty
                ? const Padding(padding: EdgeInsets.all(20), child: Text('Sổ đang trống. Lưu công thức từ màn tráng màu.', style: T.body))
                : ReorderableListView(
                    onReorderItem: lib.reorderRecipe,
                    children: [
                      for (final r in lib.recipes)
                        RecipeRow(r,
                            key: ObjectKey(r),
                            onTap: () => saveRecipe(context, r.edit, old: r),
                            trailing: RoundIcon(Icons.delete_outline_rounded, 'Xóa ${r.name}', () async {
                              if (await sure(context, 'Xóa ${r.name}?', 'Ảnh đã dùng công thức này không thay đổi.', 'Xóa')) lib.removeRecipe(r);
                            })),
                    ]))));
  }
}

Future<Recipe?> pickRecipe(BuildContext c) {
  final lib = c.library;
  if (lib.recipes.isEmpty) {
    say(c, 'Sổ công thức đang trống. Lưu công thức từ màn tráng màu trước.');
    return Future.value();
  }
  return sheet<Recipe>(c, (c) => Column(mainAxisSize: MainAxisSize.min, children: [for (final r in lib.recipes) RecipeRow(r, onTap: () => closeRoom(c, r))]));
}

/// Every film on one sheet of paper, printed from the actual picture.
Future<String?> contactSheet(BuildContext c, Plate plate, Edit edit) {
  var across = 3;
  final lib = c.library;
  return sheet<String>(
      c,
      tall: true,
      (c) => StatefulBuilder(builder: (c, set) {
            final list = orderedFilms(lib.prefs);
            final whole = edit.copy(crop: Edit.empty.crop, turns: edit.turns, frame: Frame.none, captions: const [], strokes: const [], strength: 1, character: 0, warmth: 0);
            // Of a very long picture only the middle: a tile has no room for more, and a phone no memory.
            final long = whole.content(plate.size).aspectRatio, ratio = long.clamp(.7, 1.5), kept = long < ratio ? long / ratio : ratio / long;
            final bare = whole.copy(crop: long < ratio ? Rect.fromLTWH(0, (1 - kept) / 2, 1, kept) : Rect.fromLTWH((1 - kept) / 2, 0, kept, 1));
            return Column(children: [
              Row(children: [
                const SizedBox(width: 20),
                const Expanded(child: Text('Bảng in thử', style: T.title)),
                RoundIcon(Icons.zoom_out_rounded, 'Nhỏ hơn', across < 5 ? () => set(() => across++) : null),
                RoundIcon(Icons.zoom_in_rounded, 'To hơn', across > 1 ? () => set(() => across--) : null),
                const SizedBox(width: 12),
              ]),
              Expanded(
                  child: GridView.builder(
                      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 24),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: across, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: ratio * .84),
                      itemCount: list.length,
                      itemBuilder: (_, i) => Press(
                          label: 'Phim ${list[i].name}',
                          selected: list[i].id == edit.stock?.base,
                          onTap: () => closeRoom(c, list[i].id),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: ClipRect(child: FittedBox(fit: BoxFit.cover, child: SizedBox(width: 300, height: 300 / ratio, child: ProofView(plate, bare.copy(film: list[i].dip(edit.stock?.soak ?? Soak.normal).id)))))),
                            const SizedBox(height: 4),
                            Text(list[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(color: list[i].id == edit.stock?.base ? c.room.primary : null)),
                          ])))),
            ]);
          }));
}

/// A static developed print of a plate.
class ProofView extends StatefulWidget {
  const ProofView(this.plate, this.edit, {super.key});
  final Plate plate;
  final Edit edit;
  @override
  State<ProofView> createState() => _ProofViewState();
}

class _ProofViewState extends State<ProofView> {
  final _shader = Lab.I.newShader();
  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _Proof(widget.plate, widget.edit, _shader)));
}

class _Proof extends CustomPainter {
  _Proof(this.plate, this.edit, this.shader);
  final Plate plate;
  final Edit edit;
  final dynamic shader;
  @override
  void paint(Canvas c, Size s) => Lab.I.paint(c, s, plate, edit, shader);
  @override
  bool shouldRepaint(_Proof o) => o.edit != edit || o.plate != plate;
}
