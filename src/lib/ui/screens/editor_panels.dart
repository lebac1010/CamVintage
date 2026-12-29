import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart' hide Text;

import '../../data/library.dart';
import '../../domain/clip.dart';
import '../../domain/edit.dart';
import '../../domain/film.dart';
import '../../engine/lab.dart';
import '../../engine/reel.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'editor.dart';
import 'editor_model.dart';
import 'shelf.dart';
import '../words.dart';

const _pad = EdgeInsets.symmetric(horizontal: 18);

// --------------------------------------------------------------------- film

class FilmPanel extends StatefulWidget {
  const FilmPanel(this.r, {super.key});
  final EditorState r;
  @override
  State<FilmPanel> createState() => _FilmPanelState();
}

class _FilmPanelState extends State<FilmPanel> {
  Object _group = 'all';
  int _dial = 0;
  bool _baths = false;
  EditorModel get m => widget.r.m;

  /// Another film keeps the bath that was chosen.
  void _pick(Film? f) {
    final g = f?.dip(m.edit.stock?.soak ?? Soak.normal);
    m.live(m.edit.copy(film: g?.id));
  }

  /// The rack stands still: however many films went by, it was one step.
  void _settled() => m.commit(m.edit.stock == null ? 'Bỏ phim' : 'Phim ${m.edit.stock!.title}');

  @override
  Widget build(BuildContext context) {
    final prefs = context.library.prefs, all = orderedFilms(prefs), e = m.edit;
    List<Film> by(List<String> ids) => [for (final i in ids) ?Film.byId(i)];
    final list = <Film?>[
      if (_group == 'all') null,
      ...switch (_group) {
        'fit' => m.reading?.suggest(8) ?? const <Film>[],
        'loved' => by(prefs.lovedFilms),
        'recent' => by(prefs.recentFilms),
        Family g => all.where((f) => f.family == g),
        _ => all,
      },
    ];
    final now = e.stock?.base, has = list.any((f) => f?.id == now), soak = e.stock?.soak ?? Soak.normal;
    return Column(children: [
      Row(children: [
        if (e.film != null) RoundIcon(Icons.science_outlined, 'Cách tráng: ${soak.label}', () => setState(() => _baths = !_baths), on: _baths || soak != Soak.normal),
        Expanded(
            child: _baths && e.film != null
                ? Chips<Object>(
                    items: Soak.values,
                    value: soak,
                    padding: const EdgeInsets.only(left: 6, right: 18),
                    label: (s) => (s as Soak).label,
                    onTap: (s) => m.commit('Tráng: ${(s as Soak).label}', m.edit.copy(film: e.stock!.dip(s).id)))
                : Chips<Object>(
                items: ['all', 'fit', if (prefs.lovedFilms.isNotEmpty) 'loved', if (prefs.recentFilms.isNotEmpty) 'recent', ...Family.values.where((f) => !prefs.hiddenFamilies.contains(f.name))],
                value: _group,
                padding: _pad,
                label: (g) => switch (g) { 'all' => 'Tất cả', 'fit' => 'Hợp ảnh này', 'loved' => 'Yêu thích', 'recent' => 'Vừa dùng', _ => (g as Family).label },
                onTap: (g) => setState(() => _group = g))),
        RoundIcon(Icons.grid_on_rounded, 'Bảng in thử mọi phim', () async {
          if (m.plate == null) return;
          m.pause();
          // A copy of its own: a frame still on its way would throw the shown one away.
          final own = Plate(m.plate!.image.clone(), m.plate!.blur.clone());
          final id = await contactSheet(context, own, e);
          Future.delayed(const Duration(seconds: 1), own.dispose); // The sheet is still sliding away.
          if (!mounted) return;
          if (id != null) {
            setState(() => _group = 'all');
            _pick(Film.byId(id));
            _settled();
          }
        }),
        const SizedBox(width: 8),
      ]),
      Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Chưa có phim nào ở đây', style: T.body))
              : FilmRack(
                  key: ValueKey('$_group${list.length}'),
                  films: list,
                  selected: has ? now : list.first?.id,
                  fraction: .27,
                  pull: .12 + e.strength * .7,
                  onSelect: _pick,
                  onSettled: _settled,
                  onPull: e.film == null ? null : (v) => m.live(m.edit.copy(strength: ((v - .12) / .7).clamp(0, 1))),
                  onPullEnd: () => m.commit('~Độ mạnh phim'),
                  onTapSelected: () {
                    final id = list.where((f) => f?.id == m.edit.stock?.base).firstOrNull?.id ?? list.first?.id;
                    if (id != null && id != m.edit.stock?.base) {
                      _pick(Film.byId(id));
                      return _settled();
                    }
                    if (id == null) return;
                    final on = prefs.lovedFilms.contains(id);
                    prefs.lovedFilms = on ? [for (final x in prefs.lovedFilms) if (x != id) x] : [...prefs.lovedFilms, id];
                    context.library.touch();
                    say(context, on ? 'Đã bỏ khỏi yêu thích' : 'Đã thêm ${Film.byId(id)!.name} vào yêu thích');
                    setState(() {});
                  })),
      if (e.film == null)
        Container(height: 78, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 22), child: Text('Vuốt để chọn phim. Kéo cuộn lên để màu đậm hơn.', textAlign: TextAlign.center, style: T.label.copyWith(color: context.soft)))
      else
        SizedBox(
            height: 112,
            child: Row(children: [
              SizedBox(
                  width: 104,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (i, t) in const ['Độ mạnh', 'Cá tính', 'Độ ấm'].indexed)
                      Expanded(
                          child: Press(
                          label: t,
                          selected: _dial == i,
                          onTap: () => setState(() => _dial = i),
                          child: Container(width: 104, alignment: AlignmentDirectional.centerStart, padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 4, 0), child: Snug(t, style: T.label.copyWith(color: _dial == i ? context.fg : context.soft, fontWeight: _dial == i ? FontWeight.w600 : FontWeight.w400))))),
                  ])),
              Expanded(
                  child: Ring(
                      key: ValueKey(_dial),
                      label: const ['Độ mạnh', 'Cá tính', 'Độ ấm'][_dial],
                      min: _dial == 0 ? 0 : -1,
                      zero: _dial == 0 ? 1 : 0,
                      value: [e.strength, e.character, e.warmth][_dial],
                      onChanged: (v) => m.live(switch (_dial) { 0 => m.edit.copy(strength: v), 1 => m.edit.copy(character: v), _ => m.edit.copy(warmth: v) }),
                      onEnd: () => m.commit(const ['~Độ mạnh phim', '~Cá tính phim', '~Độ ấm phim'][_dial]))),
            ])),
    ]);
  }
}

// -------------------------------------------------------------------- light

const _icons = <Tool, IconData>{
  Tool.exposure: Icons.exposure_rounded, Tool.contrast: Icons.contrast_rounded, Tool.highlights: Icons.wb_sunny_outlined, Tool.shadows: Icons.nights_stay_outlined,
  Tool.temp: Icons.thermostat_rounded, Tool.tint: Icons.invert_colors_rounded, Tool.saturation: Icons.water_drop_outlined, Tool.skin: Icons.face_rounded,
  Tool.clarity: Icons.diamond_outlined, Tool.sharpen: Icons.details_rounded, Tool.fade: Icons.gradient_rounded, Tool.vignette: Icons.vignette_outlined,
  Tool.grain: Icons.grain_rounded, Tool.grainSize: Icons.scatter_plot_outlined, Tool.halation: Icons.flare_rounded, Tool.shadowTint: Icons.format_color_fill_rounded, Tool.highlightTint: Icons.format_color_text_rounded,
};

/// Every slider bench tool, in the order the person arranged: 'meter', a [Tool], or 'hsl'.
List<Object> orderedTools(Prefs p) {
  final all = <Object>['meter', ..._icons.keys, 'hsl'], order = p.toolOrder;
  int at(Object t) {
    final i = order.indexOf(toolId(t));
    return i < 0 ? order.length + all.indexOf(t) : i;
  }

  return [...all]..sort((a, b) => at(a).compareTo(at(b)));
}

String toolId(Object t) => t is Tool ? t.name : t as String;
String toolLabel(Object t) => t is Tool ? t.label : (t == 'hsl' ? 'Từng màu' : 'Đo sáng');
IconData toolIcon(Object t) => t is Tool ? _icons[t]! : (t == 'hsl' ? Icons.palette_outlined : Icons.wb_sunny_outlined);

class LightPanel extends StatefulWidget {
  const LightPanel(this.r, {super.key});
  final EditorState r;
  @override
  State<LightPanel> createState() => _LightPanelState();
}

class _LightPanelState extends State<LightPanel> {
  Object _tool = Tool.exposure; // a Tool, 'meter' or 'hsl'
  int _band = 0, _channel = 0;
  double _meter = 1;
  Edit? _base, _measured;
  EditorModel get m => widget.r.m;

  static const _metered = [Tool.exposure, Tool.contrast, Tool.highlights, Tool.shadows];

  /// What the strength ring starts from. Already metered: back to neutral, or the ring would have nowhere to go.
  Edit get _start {
    final full = m.reading!.meter(m.edit);
    if (_metered.any((t) => (full.v(t) - m.edit.v(t)).abs() > .001)) return m.edit;
    return _metered.fold(m.edit, (e, t) => e.set(t, 0));
  }

  void _measure(double k) {
    final full = m.reading!.meter(_base!);
    var e = m.edit;
    for (final t in _metered) {
      e = e.set(t, _base!.v(t) + (full.v(t) - _base!.v(t)) * k);
    }
    m.live(_measured = e);
  }

  @override
  Widget build(BuildContext context) {
    final e = m.edit;
    final tools = orderedTools(context.library.prefs);
    Widget body() {
      if (_tool == 'meter') {
        return m.reading == null
            ? const SizedBox()
            : Ring(
                label: 'Độ mạnh đo sáng',
                value: _meter,
                min: 0,
                zero: 1,
                onChanged: (v) {
                  // Undone, pasted over or cleared meanwhile: measure from what is there now.
                  if (_base == null || !identical(m.edit, _measured)) _base = _start;
                  _meter = v;
                  _measure(v);
                },
                onEnd: () => m.commit('~Đo sáng'));
      }
      if (_tool == 'hsl') {
        final k = _band * 3 + _channel;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const SizedBox(width: 10),
            for (var i = 0; i < 6; i++)
              Press(
                  label: hslNames[i],
                  selected: _band == i,
                  onTap: () => setState(() => _band = i),
                  child: SizedBox(
                      width: 36,
                      height: 44,
                      child: Center(
                          child: Container(
                              width: _band == i ? 28 : 21,
                              height: _band == i ? 28 : 21,
                              decoration: BoxDecoration(color: const [Color(0xFFE5392B), Color(0xFFF0892D), Color(0xFFECCB3C), Color(0xFF45AA58), Color(0xFF2E79E0), Color(0xFF9350D3)][i], shape: BoxShape.circle, border: _band == i ? Border.all(color: context.fg, width: 2) : null))))),
            Expanded(child: Chips<int>(items: const [0, 1, 2], value: _channel, padding: const EdgeInsets.symmetric(horizontal: 12), label: (i) => const ['Sắc', 'Đậm', 'Sáng'][i], onTap: (i) => setState(() => _channel = i))),
          ]),
          Ring(
              key: ValueKey(k),
              label: '${hslNames[_band]}, ${const ['sắc', 'độ đậm', 'độ sáng'][_channel]}',
              value: e.hsl[k] ?? 0,
              onChanged: (v) => m.live(m.edit.setHsl(k, v)),
              onEnd: () => m.commit('~Màu ${hslNames[_band].toLowerCase()}, ${const ['sắc', 'độ đậm', 'độ sáng'][_channel]}')),
        ]);
      }
      final t = _tool as Tool, tint = t == Tool.shadowTint || t == Tool.highlightTint;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (tint)
          Padding(
              padding: _pad,
              child: Swatches([for (final c in tintColors) c.toARGB32()], tintColors[t == Tool.shadowTint ? e.shadowHue : e.highlightHue].toARGB32(), (v) {
                final i = tintColors.indexWhere((c) => c.toARGB32() == v);
                var n = t == Tool.shadowTint ? m.edit.copy(shadowHue: i) : m.edit.copy(highlightHue: i);
                if (n.v(t) == 0) n = n.set(t, .35);
                m.commit('Màu nhuộm', n);
              })),
        Ring(key: ValueKey(t), label: t.label, min: t.min, max: t.max, value: e.v(t), onChanged: (v) => m.live(m.edit.set(t, v)), onEnd: () => m.commit('~${t.label}')),
      ]);
    }

    return Column(children: [
      SizedBox(
          height: 88,
          child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: tools.length,
              itemBuilder: (_, i) {
                final t = tools[i], on = t == _tool;
                final v = t is Tool ? e.v(t) : 0.0, used = t is Tool ? v != 0 : (t == 'hsl' && e.hsl.isNotEmpty);
                final name = toolLabel(t);
                return Press(
                    label: name,
                    selected: on,
                    onTap: () {
                      setState(() => _tool = t);
                      if (t == 'meter' && m.reading != null) {
                        _base = _start;
                        _meter = 1;
                        _measure(1);
                        m.commit('Đo sáng');
                      }
                    },
                    child: SizedBox(
                        width: 76,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: on ? context.fg : context.well),
                              child: Icon(t is Tool ? _icons[t] : (t == 'hsl' ? Icons.palette_outlined : Icons.auto_fix_high_rounded), size: 21, color: on ? C.booth : context.fg)),
                          const SizedBox(height: 6),
                          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(fontSize: 12, color: used ? C.red : (on ? context.fg : context.soft))),
                        ])));
              })),
      Expanded(child: Center(child: SingleChildScrollView(child: body()))),
      if (_tool == 'hsl' && e.hsl.isNotEmpty) Align(alignment: AlignmentDirectional.centerEnd, child: SizedBox(height: 36, child: TextButton(onPressed: () => m.commit('Đặt lại từng màu', m.edit.copy(hsl: const {})), child: const Text('Đặt lại')))),
    ]);
  }
}

// --------------------------------------------------------------------- crop

class CropPanel extends StatefulWidget {
  const CropPanel(this.r, {super.key});
  final EditorState r;
  @override
  State<CropPanel> createState() => _CropPanelState();
}

class _CropPanelState extends State<CropPanel> {
  static const _ratios = <(String, double?)>[
    ('Tự do', null), ('Gốc', 0), ('1:1', 1), ('2:3', 2 / 3), ('3:2', 3 / 2), ('3:4', 3 / 4), ('4:3', 4 / 3), ('4:5', 4 / 5), ('5:4', 5 / 4), ('9:16', 9 / 16), ('16:9', 16 / 9), //
  ];
  (String, double?) get _r => widget.r.shape ?? _ratios.first;
  Tool _dial = Tool.straighten;
  EditorModel get m => widget.r.m;

  /// The largest centred box of the wanted shape.
  static Rect fit(Size frame, double q) {
    final k = frame.aspectRatio;
    return q > k ? Rect.fromLTWH(0, (1 - k / q) / 2, 1, k / q) : Rect.fromLTWH((1 - q / k) / 2, 0, q / k, 1);
  }

  void _choose((String, double?) x) {
    setState(() => widget.r.shape = x);
    if (m.plate == null) return;
    final f = m.edit.framed(m.plate!.size), q = x.$2 == 0 ? f.aspectRatio : x.$2;
    widget.r.refresh(() => widget.r.ratio = q);
    if (q != null) m.commit('Khung ${x.$1}', m.edit.copy(crop: fit(f, q)));
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        Chips<(String, double?)>(items: _ratios, value: _r, padding: _pad, label: (x) => x.$1, onTap: _choose),
        Row(children: [
          const SizedBox(width: 12),
          RoundIcon(Icons.rotate_90_degrees_cw_outlined, 'Xoay 90 độ', () {
            m.commit('Xoay', m.edit.turned());
            if (_r.$2 != null) _choose(_r);
          }),
          RoundIcon(Icons.flip_rounded, 'Lật gương', () {
            m.commit('Lật gương', m.edit.mirrored());
          }, on: m.edit.flip),
          Expanded(child: Chips<Tool>(items: const [Tool.straighten, Tool.skewX, Tool.skewY], value: _dial, label: (t) => t.label, onTap: (t) => setState(() => _dial = t))),
        ]),
        Ring(
            key: ValueKey(_dial),
            label: _dial.label,
            value: m.edit.v(_dial),
            show: _dial == Tool.straighten ? (v) => '${dec(v * 25)}°' : null,
            onChanged: (v) => m.live(m.edit.set(_dial, v)),
            onEnd: () => m.commit('~${_dial.label}')),
      ]);
}

// -------------------------------------------------------------------- brush

class BrushPanel extends StatelessWidget {
  const BrushPanel(this.r, {super.key});
  final EditorState r;
  @override
  Widget build(BuildContext context) {
    final modes = [BrushMode.dodge, BrushMode.burn, if (!r.m.isVideo) BrushMode.remove];
    return Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      Chips<BrushMode>(items: modes, value: r.brush, padding: _pad, label: (b) => switch (b) { BrushMode.dodge => 'Tô sáng', BrushMode.burn => 'Tô tối', _ => 'Xóa vật thể' }, onTap: (b) => r.refresh(() => r.brush = b)),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (s, d, name) in const [(.02, 14.0, 'Cọ nhỏ'), (.05, 26.0, 'Cọ vừa'), (.11, 42.0, 'Cọ lớn')])
          Press(
              label: name,
              selected: r.brushSize == s,
              onTap: () => r.refresh(() => r.brushSize = s),
              child: SizedBox(width: 76, height: 60, child: Center(child: Container(width: d, height: d, decoration: BoxDecoration(shape: BoxShape.circle, color: r.brushSize == s ? C.red : context.fg.withValues(alpha: .35)))))),
      ]),
      Padding(
          padding: _pad,
          child: Text(
              r.brush == BrushMode.remove ? 'Tô kín vật cần xóa. Nền được vá từ chính tấm ảnh, ngay trên máy.' : 'Tô một ngón. Dùng hai ngón để phóng to.',
              textAlign: TextAlign.center,
              style: T.label.copyWith(color: context.soft, fontWeight: FontWeight.w400))),
      if (r.m.edit.strokes.isNotEmpty && r.brush != BrushMode.remove) TextButton(onPressed: () => r.m.commit('Lau hết nét cọ', r.m.edit.copy(strokes: const [])), child: const Text('Lau hết nét cọ')),
    ]);
  }
}

// ----------------------------------------------------------------------- fx

class FxPanel extends StatefulWidget {
  const FxPanel(this.r, {super.key});
  final EditorState r;
  @override
  State<FxPanel> createState() => _FxPanelState();
}

class _FxPanelState extends State<FxPanel> {
  int _group = 0, _wear = 0;
  EditorModel get m => widget.r.m;
  static final _rnd = math.Random();

  Widget _cards<X>(List<X> items, X now, String Function(X) label, Edit Function(X) make, ValueChanged<X> tap) => SizedBox(
      height: 98,
      child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: _pad,
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) => Press(
              label: label(items[i]),
              selected: items[i] == now,
              onTap: () => tap(items[i]),
              child: SizedBox(
                  width: 76,
                  child: Column(children: [
                    Container(
                        width: 76,
                        height: 72,
                        decoration: BoxDecoration(border: Border.all(color: items[i] == now ? C.red : Colors.transparent, width: 2.5)),
                        child: m.plate == null || m.isVideo && m.playing ? const SizedBox() : ClipRect(child: FittedBox(fit: BoxFit.cover, child: SizedBox(width: 160, height: 160 / m.edit.content(m.plate!.size).aspectRatio, child: ProofView(m.plate!, make(items[i])))))),
                    const SizedBox(height: 5),
                    Text(label(items[i]), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label.copyWith(fontSize: 12, color: items[i] == now ? context.fg : context.soft)),
                  ])))));

  @override
  Widget build(BuildContext context) {
    final e = m.edit, plain = e.copy(captions: const [], strokes: const [], frame: Frame.none);
    return Column(children: [
      Chips<int>(items: const [0, 1, 2], value: _group, padding: _pad, label: (i) => const ['Biến dạng', 'Ánh sáng lọt', 'Dấu thời gian'][i], onTap: (i) => setState(() => _group = i)),
      if (_group == 0) ...[
        _cards<Fx>(Fx.values, e.fx, (f) => f.label, (f) => plain.copy(fx: f), (f) => m.commit(f == Fx.none ? 'Bỏ hiệu ứng' : f.label, m.edit.copy(fx: f, fxSeed: f == e.fx ? _rnd.nextDouble() : e.fxSeed))),
        if (e.fx != Fx.none) Expanded(child: Ring(label: 'Cường độ', min: 0, zero: .6, value: e.fxAmount, onChanged: (v) => m.live(m.edit.copy(fxAmount: v)), onEnd: () => m.commit('~Cường độ hiệu ứng'))),
      ],
      if (_group == 1) ...[
        _cards<Leak>(Leak.values, e.leak, (f) => f.label, (f) => plain.copy(leak: f), (f) => m.commit(f == Leak.none ? 'Bỏ ánh sáng lọt' : f.label, m.edit.copy(leak: f, leakSeed: f == e.leak ? _rnd.nextDouble() : e.leakSeed))),
        if (e.leak != Leak.none)
          Expanded(
              child: Row(children: [
            const SizedBox(width: 10),
            RoundIcon(Icons.casino_outlined, 'Đổi vệt sáng khác', () => m.commit('Đổi vệt sáng', m.edit.copy(leakSeed: _rnd.nextDouble(), leakHue: _rnd.nextDouble() * .4 - .2))),
            Expanded(child: Ring(label: 'Độ sáng', min: 0, zero: .8, value: e.leakAmount, onChanged: (v) => m.live(m.edit.copy(leakAmount: v)), onEnd: () => m.commit('~Độ sáng vệt lọt'))),
          ])),
      ],
      if (_group == 2) ...[
        const SizedBox(height: 14),
        Chips<int>(items: const [0, 1, 2], value: _wear, padding: _pad, label: (i) => const ['Bụi', 'Xước', 'Cháy mép'][i], onTap: (i) => setState(() => _wear = i)),
        const SizedBox(height: 8),
        Ring(
            key: ValueKey(_wear),
            label: const ['Bụi', 'Xước', 'Cháy mép'][_wear],
            min: 0,
            value: [e.dust, e.scratch, e.burnEdge][_wear],
            onChanged: (v) => m.live(switch (_wear) { 0 => m.edit.copy(dust: v), 1 => m.edit.copy(scratch: v), _ => m.edit.copy(burnEdge: v) }),
            onEnd: () => m.commit(const ['~Bụi', '~Xước', '~Cháy mép'][_wear])),
      ],
    ]);
  }
}

// ------------------------------------------------------------------- frames

const inkColors = [0xFFF4EFE7, 0xFF141210, 0xFFFF3A20, 0xFFF08A2C, 0xFFEBC93F, 0xFF3E8E5A, 0xFF2A6FB5, 0xFF8A4FC0, 0xFFE58AA8, 0xFF8A7B6E];

class FramePanel extends StatelessWidget {
  const FramePanel(this.r, {super.key});
  final EditorState r;
  @override
  Widget build(BuildContext context) {
    final m = r.m, e = m.edit;
    return Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      Chips<Frame>(items: Frame.values, value: e.frame, padding: _pad, label: (f) => f.label, onTap: (f) => m.commit(f == Frame.none ? 'Bỏ viền' : f.label, m.edit.copy(frame: f))),
      if (e.frame == Frame.color) Padding(padding: _pad, child: Swatches(inkColors, e.frameColor, (v) => m.commit('Màu viền', m.edit.copy(frameColor: v)))),
      SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 18),
          title: const Text('In ngày chụp ở góc ảnh', style: T.strong),
          value: e.stamp,
          onChanged: (v) => m.commit(v ? 'In ngày' : 'Bỏ ngày', m.edit.copy(stamp: v))),
    ]);
  }
}

// -------------------------------------------------------------------- words

Caption? _copied;

class WordsPanel extends StatefulWidget {
  const WordsPanel(this.r, {super.key});
  final EditorState r;
  @override
  State<WordsPanel> createState() => _WordsPanelState();
}

class _WordsPanelState extends State<WordsPanel> {
  int _dial = 0;
  EditorModel get m => widget.r.m;
  int get _i => widget.r.caption;

  Future<void> _add([Caption? c]) async {
    if (c == null) {
      final t = await askText(context, 'Chữ trên ảnh', max: Caption.limit, yes: 'Đặt lên ảnh', lines: 4);
      if (t == null || t.isEmpty) return;
      c = Caption(t);
    }
    m.commit('Thêm chữ', m.edit.copy(captions: [...m.edit.captions, c]));
    widget.r.refresh(() => widget.r.caption = m.edit.captions.length - 1);
  }

  void _set(Caption c, {bool live = false, String label = 'Sửa chữ'}) {
    final l = [...m.edit.captions];
    l[_i] = c;
    live ? m.live(m.edit.copy(captions: l)) : m.commit(label, m.edit.copy(captions: l));
  }

  @override
  Widget build(BuildContext context) {
    final l = m.edit.captions, c = _i >= 0 && _i < l.length ? l[_i] : null;
    if (c == null) {
      return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          FilledButton(onPressed: _add, child: const Text('Thêm chữ')),
          if (_copied != null) ...[const SizedBox(width: 10), OutlinedButton(onPressed: () => _add(_copied!.copy(pos: const Offset(.5, .5))), child: const Text('Dán chữ'))],
        ]),
        const SizedBox(height: 14),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Text(l.isEmpty ? 'Chữ được in cùng ảnh, ngoài lớp hạt phim.' : 'Chạm vào chữ trên ảnh để sửa.', textAlign: TextAlign.center, style: T.label.copyWith(color: context.soft))),
      ]);
    }
    return SingleChildScrollView(
        child: Column(children: [
      SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
            RoundIcon(Icons.edit_outlined, 'Sửa nội dung', () async {
              final t = await askText(context, 'Chữ trên ảnh', initial: c.text, max: Caption.limit, yes: 'Xong', lines: 4);
              if (t != null && t.isNotEmpty) _set(c.copy(text: t));
            }),
            RoundIcon(Icons.text_fields_rounded, 'Đổi phông', () => _set(c.copy(font: (c.font + 1) % 3))),
            RoundIcon(const [Icons.format_align_left_rounded, Icons.format_align_center_rounded, Icons.format_align_right_rounded, Icons.format_align_justify_rounded][c.align], 'Căn lề', () => _set(c.copy(align: (c.align + 1) % 4))),
            RoundIcon(Icons.keyboard_capslock_rounded, 'In hoa toàn bộ', () => _set(c.copy(caps: !c.caps)), on: c.caps),
            RoundIcon(Icons.copy_rounded, 'Chép chữ', () {
              _copied = c;
              say(context, 'Đã chép chữ');
            }),
            RoundIcon(Icons.add_rounded, 'Thêm chữ khác', _add),
            RoundIcon(Icons.delete_outline_rounded, 'Xóa chữ', () {
              final n = [...l]..removeAt(_i);
              widget.r.refresh(() => widget.r.caption = -1);
              m.commit('Xóa chữ', m.edit.copy(captions: n));
            }),
          ])),
      Padding(padding: _pad, child: Swatches(inkColors, c.color, (v) => _set(c.copy(color: v)))),
      Row(children: [
        SizedBox(
            width: 92,
            child: Column(children: [
              for (final (i, t) in const ['Cỡ', 'Xoay'].indexed)
                Press(label: t, selected: _dial == i, onTap: () => setState(() => _dial = i), child: Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 18), child: Text(t, style: T.label.copyWith(color: _dial == i ? context.fg : context.soft)))),
            ])),
        Expanded(
            child: _dial == 0
                ? Ring(key: const ValueKey(0), label: 'Cỡ chữ', min: .02, max: .6, zero: .09, value: c.size, show: (v) => '${(v * 100).round()}', onChanged: (v) => _set(c.copy(size: v), live: true), onEnd: () => m.commit('~Cỡ chữ'))
                : Ring(key: const ValueKey(1), label: 'Xoay chữ', min: -math.pi, max: math.pi, value: c.angle.remainder(math.pi * 2).clamp(-math.pi, math.pi), show: (v) => '${(v * 180 / math.pi).round()}°', onChanged: (v) => _set(c.copy(angle: v), live: true), onEnd: () => m.commit('~Xoay chữ'))),
      ]),
    ]));
  }
}

// --------------------------------------------------------------------- time

class TimePanel extends StatefulWidget {
  const TimePanel(this.r, {super.key});
  final EditorState r;
  @override
  State<TimePanel> createState() => _TimePanelState();
}

class _TimePanelState extends State<TimePanel> {
  int _group = 0;
  (double, double)? _span; // stretch that gets the next speed
  EditorModel get m => widget.r.m;
  Cut get c => m.clip!;

  @override
  Widget build(BuildContext context) {
    final span = _span ?? (c.start, c.end);
    final speed = c.pieces.where((p) => p.from <= (span.$1 + span.$2) / 2 && p.to >= (span.$1 + span.$2) / 2).firstOrNull?.speed ?? 1;
    String sec(double v) => '${dec(v)} giây';
    return Column(children: [
      Chips<int>(items: const [0, 1, 2], value: _group, padding: _pad, label: (i) => const ['Cắt đoạn', 'Tốc độ', 'Tiếng và chiều chạy'][i], onTap: (i) => setState(() => _group = i)),
      Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 14, 6),
          child: Timeline(m, range: _group == 1 ? span : (c.start, c.end), onRange: (a, b, end) {
            if (_group == 1) {
              setState(() => _span = (a.clamp(c.start, c.end), b.clamp(c.start, c.end)));
            } else {
              final n = c.copy(start: a, end: b);
              m.live(m.edit, clip: n);
              if (end) {
                _span = null;
                m.commit('Cắt đoạn', null, n);
                m.seek(0);
              }
            }
          })),
      Expanded(
          child: switch (_group) {
        0 => Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: Text('Giữ lại ${sec(c.end - c.start)} trên ${sec(c.length)}. Thành phẩm dài ${sec(c.duration)}.', textAlign: TextAlign.center, style: T.label.copyWith(color: context.soft)))),
        1 => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Ring(
                key: ValueKey(span),
                label: 'Tốc độ đoạn đã chọn',
                min: 0,
                max: speeds.length - 1.0,
                zero: speeds.indexOf(1.0) + .0,
                value: speeds.indexOf(speed) + .0,
                show: (v) => '${dec(speeds[v.round()], speeds[v.round()] % 1 == 0 ? 0 : 1)}×',
                onChanged: (v) => _pending = speeds[v.round()],
                onEnd: () {
                  if (_pending case final v?) m.commit('Tốc độ $v×', null, c.pace(span.$1, span.$2, v));
                  _pending = null;
                }),
            if (c.slowest * m.fps < 29.5)
              SizedBox(
                  height: 38,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('Làm mượt đoạn chậm', style: T.label),
                    const SizedBox(width: 8),
                    Switch(value: c.smooth, onChanged: (v) => m.commit(v ? 'Làm mượt' : 'Bỏ làm mượt', null, c.copy(smooth: v))),
                  ])),
          ]),
        _ => Row(children: [
            const SizedBox(width: 12),
            RoundIcon(Icons.fast_rewind_rounded, 'Chạy ngược', () => m.commit('Chạy ngược', null, c.copy(reverse: !c.reverse)), on: c.reverse),
            RoundIcon(Icons.repeat_rounded, 'Tới rồi lùi', () => m.commit('Tới rồi lùi', null, c.copy(bounce: !c.bounce)), on: c.bounce),
            Expanded(
                child: Ring(
                    label: 'Âm lượng',
                    min: 0,
                    max: 2,
                    zero: 1,
                    value: c.volume,
                    show: (v) => v == 0 ? 'Tắt tiếng' : '${(v * 100).round()}',
                    onChanged: (v) => _volume = v,
                    onEnd: () {
                      if (_volume case final v?) m.commit('~Âm lượng', null, c.copy(volume: v));
                      _volume = null;
                    })),
          ]),
      }),
    ]);
  }

  double? _pending, _volume;
}

/// Film strip of the source with two handles and the playhead.
class Timeline extends StatefulWidget {
  const Timeline(this.m, {super.key, required this.range, required this.onRange});
  final EditorModel m;
  final (double, double) range;
  final void Function(double a, double b, bool end) onRange;
  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  final _frames = <Plate>[];
  int _hand = 0; // -1 left, 1 right, 0 playhead
  late (double, double) _now = widget.range;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(Timeline o) {
    super.didUpdateWidget(o);
    if (_hand == 0) _now = widget.range;
  }

  Future<void> _load() async {
    final len = widget.m.clip!.length;
    int? id;
    try {
      id = await Codecs.I.open(widget.m.library.pathOf(widget.m.media.file), 120);
      for (var i = 0; i < 8 && mounted; i++) {
        final p = await Lab.I.fromImage(await Codecs.I.frame(id, len * (i + .5) / 8));
        if (!mounted) return p.dispose();
        setState(() => _frames.add(p));
      }
    } catch (e) {
      debugPrint('timeline: $e');
    } finally {
      if (id != null) Codecs.I.close(id);
    }
  }

  @override
  void dispose() {
    for (final f in _frames) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) {
        final w = b.maxWidth, c = widget.m.clip!, len = c.length;
        void head(double x) => widget.m.seek(c.outputAt((x / w * len).clamp(c.start, c.end)));
        return Semantics(
            label: tr('Dòng thời gian, từ ${dec(_now.$1)} đến ${dec(_now.$2)} giây'),
            child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down, // A handle is taken where the finger landed.
                onTapDown: (d) => head(d.localPosition.dx),
                onHorizontalDragStart: (d) {
                  final x = d.localPosition.dx, a = _now.$1 / len * w, z = _now.$2 / len * w;
                  _hand = (x - a).abs() < 26 && (x - a).abs() <= (x - z).abs() ? -1 : ((x - z).abs() < 26 ? 1 : 0);
                },
                onHorizontalDragUpdate: (d) {
                  final t = (d.localPosition.dx / w * len).clamp(0.0, len);
                  if (_hand == 0) return head(d.localPosition.dx);
                  setState(() => _now = _hand < 0 ? (math.min(t, _now.$2 - .1).clamp(0, len), _now.$2) : (_now.$1, math.max(t, _now.$1 + .1).clamp(0, len)));
                  widget.onRange(_now.$1, _now.$2, false);
                },
                onHorizontalDragEnd: (_) {
                  if (_hand != 0) widget.onRange(_now.$1, _now.$2, true);
                  _hand = 0;
                },
                child: SizedBox(
                    height: 52,
                    width: w,
                    child: Stack(textDirection: TextDirection.ltr, children: [
                      Positioned.fill(child: Row(textDirection: TextDirection.ltr, children: [for (var i = 0; i < 8; i++) Expanded(child: i < _frames.length ? RawImage(image: _frames[i].image, fit: BoxFit.cover, height: 52) : const ColoredBox(color: C.booth2, child: SizedBox.expand()))])),
                      Positioned.fill(child: ListenableBuilder(listenable: widget.m, builder: (_, _) => CustomPaint(painter: _Rail(_now, c, widget.m.t, context.room.primary)))),
                    ]))));
      });
}

class _Rail extends CustomPainter {
  _Rail(this.range, this.clip, this.t, this.red);
  final (double, double) range;
  final Cut clip;
  final double t;
  final Color red;
  @override
  void paint(Canvas c, Size s) {
    double x(double v) => v / clip.length * s.width;
    final a = x(range.$1), b = x(range.$2);
    final shade = Paint()..color = const Color(0xBB101010);
    c.drawRect(Rect.fromLTRB(0, 0, a, s.height), shade);
    c.drawRect(Rect.fromLTRB(b, 0, s.width, s.height), shade);
    for (final p in clip.paces) {
      c.drawRect(Rect.fromLTRB(x(p.from), s.height - 5, x(p.to), s.height), Paint()..color = p.speed < 1 ? const Color(0xFF6FB7E8) : const Color(0xFFF2A53A));
    }
    c.drawRRect(RRect.fromLTRBR(a, 0, b, s.height, const Radius.circular(3)), Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = red);
    for (final h in [a, b]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(h.clamp(5, s.width - 5), s.height / 2), width: 10, height: s.height), const Radius.circular(4)), Paint()..color = red);
      c.drawLine(Offset(h.clamp(5, s.width - 5), s.height * .35), Offset(h.clamp(5, s.width - 5), s.height * .65), Paint()..color = C.dark..strokeWidth = 1.6);
    }
    final q = x(clip.sourceAt(t));
    c.drawLine(Offset(q, -3), Offset(q, s.height + 3), Paint()..color = Colors.white..strokeWidth = 2.4);
  }

  @override
  bool shouldRepaint(_Rail o) => true;
}
