import 'dart:io';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/library.dart';
import '../../data/phone.dart';
import '../../domain/film.dart';
import '../../domain/prompts.dart';
import '../../engine/reel.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import 'board_room.dart';
import 'camera.dart';
import 'viewer.dart';
import '../words.dart';

/// Prints the chosen pictures and carries them to a social app. [week] marks them as that week's answer.
Future<void> publish(BuildContext c, List<Photo> photos, {int? week}) async {
  if (photos.length > 10 && !await sure(c, 'Đăng 10 tấm đầu?', 'Các mạng xã hội nhận tối đa 10 tấm mỗi bài.', 'Tiếp tục')) return;
  if (c.mounted) await Navigator.push(c, Lift(PublishRoom(photos.take(10).toList(), week: week)));
}

class PublishRoom extends StatefulWidget {
  const PublishRoom(this.photos, {super.key, this.week});
  final List<Photo> photos;
  final int? week;
  @override
  State<PublishRoom> createState() => _PublishRoomState();
}

class _PublishRoomState extends State<PublishRoom> with WidgetsBindingObserver {
  final _text = TextEditingController(), _cutter = Cutter();
  List<Network>? _nets;
  List<String>? _prints;
  double? _progress;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look();
  }

  /// Someone may come back from the store with a new app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) => s == AppLifecycleState.resumed ? _look() : null;

  String get _mime {
    final films = widget.photos.where((p) => p.moves).length;
    return films == 0 ? 'image/jpeg' : (films == widget.photos.length ? 'video/mp4' : '*/*');
  }

  Future<void> _look() async {
    final n = await Phone.networks(_mime, many: widget.photos.length > 1);
    if (mounted) setState(() => _nets = n);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cutter.cancel();
    _text.dispose();
    super.dispose();
  }

  static const _brand = 'retroreel';
  List<String> get _tags => [
        if (widget.week != null) hashtag('$_brand${tr(Prompt.of(widget.week!).title)}'),
        for (final id in {for (final p in widget.photos) ?p.edit.stock?.base}) hashtag(tr('phim ${Film.byId(id)!.name}')),
        _brand,
        'filmlook',
      ];

  /// Prints once; the same prints then go to as many apps as wanted. Location never goes along.
  Future<List<String>?> _print() async => _prints ?? (widget.photos.any((p) => p.moves) ? await Phone.during(tr('Đang dựng phim'), _develop) : await _develop());

  Future<List<String>?> _develop() async {
    final lib = context.library, out = <String>[], n = widget.photos.length;
    setState(() => _progress = 0);
    await WakelockPlus.enable().catchError((_) {});
    try {
      for (var i = 0; i < n; i++) {
        final p = widget.photos[i];
        final f = await lib.export(p, side: p.moves ? 1920 : 2160, quality: 94, place: false, cutter: _cutter, onProgress: (v) => mounted ? setState(() => _progress = (i + v) / n) : null);
        if (f == null || !mounted) return null;
        out.add(f.path);
        setState(() => _progress = (i + 1) / n);
      }
      return _prints = out;
    } catch (e) {
      debugPrint('publish: $e');
      if (mounted) say(context, 'Chưa chuẩn bị được ảnh để đăng');
      return null;
    } finally {
      WakelockPlus.disable().ignore();
      if (mounted) setState(() => _progress = null);
    }
  }

  Future<void> _go(Network? to) async {
    if (_sending) return;
    _sending = true;
    try {
      await _carry(to);
    } catch (e) {
      debugPrint('share: $e');
      if (mounted) say(context, 'Chưa chuẩn bị được ảnh để đăng');
    } finally {
      _sending = false;
    }
  }

  Future<void> _carry(Network? to) async {
    final lib = context.library, files = await _print(), text = _text.text.trim();
    if (files == null) return;
    await Phone.front(); // Finished behind another app: wait to be looked at again.
    if (!mounted) return;
    // Instagram and Facebook drop text sent along with a picture, so it also waits on the clipboard.
    if (text.isNotEmpty) await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    var ok = false;
    if (to != null) {
      if (text.isNotEmpty) say(context, 'Đã chép lời. Dán vào ${to.name} nếu ô chữ còn trống.');
      // Instagram on iOS takes the picture from the photo library.
      if (Platform.isIOS && !await Gal.hasAccess() && !await Gal.requestAccess()) return mounted ? say(context, 'RetroReel cần quyền lưu ảnh vào máy') : null;
      ok = await Phone.send(to.package, files, _mime, text);
      if (!ok && mounted) return say(context, '${to.name} không nhận ${files.length > 1 ? 'cả loạt này' : 'tệp này'}. Thử Ứng dụng khác.');
    } else {
      final r = await SharePlus.instance.share(ShareParams(files: [for (final f in files) XFile(f, mimeType: f.endsWith('.mp4') ? 'video/mp4' : 'image/jpeg')], text: text.isEmpty ? null : text, sharePositionOrigin: shareSpot(context)));
      ok = r.status == ShareResultStatus.success;
    }
    if (ok) {
      lib.sent([for (final p in widget.photos) p.id], week: widget.week);
      if (mounted) context.analytics.logShareHandoff(mediaKind: widget.photos.any((p) => p.moves) ? 'video' : 'photo');
    }
  }

  void _tag(String t) {
    final now = _text.text;
    if (now.split(RegExp(r'\s+')).contains('#$t')) return;
    _text.text = now.isEmpty || now.endsWith(' ') || now.endsWith('\n') ? '$now#$t ' : '$now #$t ';
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.library, busy = _progress != null, nets = _nets;
    // With the keyboard up on a low window the pictures make room for the words.
    final keys = MediaQuery.viewInsetsOf(context).bottom, tight = keys > 0 && MediaQuery.sizeOf(context).height - keys < 620;
    return Scaffold(
        appBar: Bar(widget.week == null ? 'Đăng' : 'Đề: ${Prompt.of(widget.week!).title}'),
        body: Sides(ListView(padding: const EdgeInsets.only(bottom: 40), children: [
          AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: tight ? 110 : 300,
              child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  itemCount: widget.photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(color: Color(0xFFF7F3EB), boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 10))]),
                      child: AspectRatio(aspectRatio: widget.photos[i].aspect, child: thumbOf(lib.thumb(widget.photos[i])))))),
          Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 0),
              child: TextField(controller: _text, minLines: 2, maxLines: 6, maxLength: 2200, decoration: InputDecoration(hintText: tr('Kể một câu về tấm này')))),
          SizedBox(
              height: 44,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
                for (final t in _tags)
                  Press(
                      label: 'Thêm thẻ #$t',
                      onTap: () => _tag(t),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text('#$t', style: T.strong.copyWith(color: context.room.primary))))),
              ])),
          const SizedBox(height: 14),
          if (busy)
            Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Đang in ${(_progress! * 100).round()}%', style: T.title),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: _progress, minHeight: 5),
                ]))
          else ...[
            if (nets != null && nets.isNotEmpty) ...[
              const Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 0, 20, 10), child: Text('Mang tới', style: T.title)),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Wrap(children: [
                    for (final n in nets)
                      Press(
                          label: 'Đăng lên ${n.name}',
                          onTap: () => _go(n),
                          child: SizedBox(
                              width: 88,
                              height: 100,
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Image.memory(n.icon!, width: 54, height: 54, gaplessPlayback: true),
                                const SizedBox(height: 8),
                                Text(n.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label),
                              ]))),
                  ])),
              if (Platform.isIOS) Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('Instagram mở ảnh từ thư viện của máy, nên một bản được lưu vào đó trước.', style: T.label.copyWith(color: context.soft, height: 1.5, fontWeight: FontWeight.w400))),
              const SizedBox(height: 10),
            ],
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: (nets?.isEmpty ?? true)
                    ? FilledButton.icon(onPressed: () => _go(null), icon: const Icon(Icons.ios_share_rounded), label: const Text('Chọn nơi đăng'))
                    : OutlinedButton.icon(onPressed: () => _go(null), icon: const Icon(Icons.ios_share_rounded), label: const Text('Ứng dụng khác'))),
            Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 0),
                child: Text('RetroReel in ảnh rồi mở ứng dụng bạn chọn. Bạn đăng bằng tài khoản sẵn có ở đó. Vị trí chụp không đi kèm.', style: T.label.copyWith(color: context.soft, height: 1.5, fontWeight: FontWeight.w400))),
          ],
        ])));
  }
}

/// The way out of the darkroom: this week's prompt, and everything already sent.
class Outside extends StatelessWidget {
  const Outside({super.key});

  Future<void> _pick(BuildContext c, {int? week}) async {
    final p = await pickPhotos(c, max: 10, movie: true, boards: true);
    if (p != null && p.isNotEmpty && c.mounted) await publish(c, p, week: week);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.library;
    return SafeArea(
        bottom: false,
        child: ListenableBuilder(
            listenable: lib,
            builder: (context, _) {
              final now = DateTime.now(), week = Prompt.weekOf(now), d = Prompt.of(week), left = Prompt.daysLeft(now);
              final sent = [for (final p in lib.photos) if (p.posted) p], ids = [for (final p in sent) p.id];
              return CustomScrollView(slivers: [
                SliverList.list(children: [
                  const Padding(padding: EdgeInsetsDirectional.fromSTEB(20, 16, 20, 14), child: Text('Đăng', style: T.display)),
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: FilledButton(onPressed: () => _pick(context), child: const Text('Chọn ảnh, video để đăng'))),
                  Container(
                      margin: const EdgeInsetsDirectional.fromSTEB(20, 22, 20, 0),
                      padding: const EdgeInsetsDirectional.fromSTEB(18, 18, 18, 14),
                      color: C.paper,
                      child: Theme(
                          data: hienTheme(dark: false),
                          child: DefaultTextStyle.merge(
                              style: const TextStyle(color: C.ink),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Đề tuần này, còn $left ngày', style: T.strong),
                                const SizedBox(height: 6),
                                Text(d.title, style: T.display.copyWith(fontSize: 34)),
                                const SizedBox(height: 8),
                                Text(d.brief, style: T.body.copyWith(fontSize: 17)),
                                for (final t in d.tips) Padding(padding: const EdgeInsets.only(top: 8), child: Text('$t.', style: T.body)),
                                const SizedBox(height: 14),
                                Row(children: [
                                  Expanded(child: FilledButton(onPressed: () => Navigator.push(context, Lift(const CameraRoom())), child: const Text('Đi chụp'))),
                                  const SizedBox(width: 10),
                                  Expanded(child: OutlinedButton(onPressed: () => _pick(context, week: week), child: Text(lib.prefs.answers.contains(week) ? 'Đăng thêm' : 'Đăng bài'))),
                                ]),
                              ])))),
                  Press(
                      label: 'Các đề trước',
                      onTap: () => Navigator.push(context, Lift(const _Prompts())),
                      child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 14, 14),
                          child: Row(children: [
                            Expanded(child: Text(lib.prefs.answers.isEmpty ? 'Các đề trước' : 'Các đề trước, bạn đã làm ${lib.prefs.answers.length}', style: T.strong)),
                            Icon(Icons.chevron_right_rounded, color: context.soft),
                          ]))),
                  Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 12),
                      child: Text(sent.isEmpty ? 'Chưa gửi tấm nào đi' : 'Đã gửi đi, ${sent.length} tấm', style: T.title)),
                ]),
                SliverPadding(
                    padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 4, 130),
                    sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: acrossOf(context), mainAxisSpacing: 4, crossAxisSpacing: 4),
                        itemCount: sent.length,
                        itemBuilder: (_, i) => Press(
                            label: '${sent[i].kind.label} đã gửi ${i + 1}',
                            onTap: () => Navigator.push(context, Lift(Viewer(ids: ids, start: ids[i]))),
                            child: thumbOf(lib.thumb(sent[i]))))),
              ]);
            }));
  }
}

class _Prompts extends StatelessWidget {
  const _Prompts();
  @override
  Widget build(BuildContext context) {
    final now = Prompt.weekOf(DateTime.now()), done = context.library.prefs.answers;
    return Scaffold(
        appBar: const Bar('Các đề trước'),
        body: Sides(ListView(padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 40), children: [
          for (var w = now - 1; w >= 0 && w > now - prompts.length; w--)
            Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(Prompt.of(w).title, style: T.title),
                  const SizedBox(height: 4),
                  Text(Prompt.of(w).brief, style: T.body),
                  if (done.contains(w)) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Bạn đã làm', style: T.strong.copyWith(color: context.room.primary))),
                ])),
        ])));
  }
}
