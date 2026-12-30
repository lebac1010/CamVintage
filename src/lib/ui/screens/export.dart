import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/library.dart';
import '../../data/phone.dart';
import '../../engine/reel.dart';
import '../rate.dart';
import '../scope.dart';
import '../theme.dart';
import '../widgets/parts.dart';
import '../words.dart';

Future<void> exportSheet(BuildContext c, List<Photo> photos) => sheet(c, drag: false, (_) => Padding(padding: const EdgeInsets.only(top: 22), child: _Export(photos, c))); // A sheet pulled down by accident would end a long export.

class _Export extends StatefulWidget {
  const _Export(this.photos, this.host);
  final List<Photo> photos;
  final BuildContext host;
  @override
  State<_Export> createState() => _ExportState();
}

class _ExportState extends State<_Export> {
  late final _prefs = widget.host.library.prefs;
  static const _photoSides = [2048, 3000, 4096, 8192], _movieSides = [854, 1280, 1920];
  late int _side = _photoSides.contains(_prefs.longSide) ? _prefs.longSide : 4096, _quality = _prefs.quality;
  late int _movie = _movieSides.contains(_prefs.movieSide) ? _prefs.movieSide : 1920;
  late bool _place = _prefs.sharePlace;
  Cutter? _cutter;
  double? _progress;
  int _at = 0;
  bool _stop = false;
  bool get _moves => widget.photos.any((p) => p.moves);
  bool get _stills => widget.photos.any((p) => !p.moves);

  @override
  void dispose() {
    _stop = true;
    _cutter?.cancel();
    super.dispose();
  }

  Future<void> _go({required bool share}) async {
    if (_progress != null) return;
    final lib = widget.host.library, analytics = widget.host.analytics, files = <XFile>[], host = widget.host, spot = shareSpot(context);
    final mediaKind = _moves ? 'video' : 'photo', destination = share ? 'share' : 'library';
    analytics.logExportStarted(mediaKind: mediaKind, destination: destination);
    _prefs
      ..longSide = _side
      ..movieSide = _movie
      ..quality = _quality; // The place counts for this time only; "Tôi" keeps the rule.
    lib.save().ignore();
    setState(() => _progress = 0);
    var ok = 0, lent = false, finishedLogged = false;
    Object? trouble;
    await WakelockPlus.enable().catchError((_) {});
    try {
      // On iOS an album would need the whole photo library, and could not be made with only a part of it shared.
      final album = Platform.isIOS ? null : 'RetroReel';
      if (!share && !await Gal.hasAccess(toAlbum: album != null) && !await Gal.requestAccess(toAlbum: album != null)) throw const Unsupported('RetroReel cần quyền lưu ảnh vào máy');
      Future<void> all() async {
        for (_at = 0; _at < widget.photos.length; _at++) {
          final p = widget.photos[_at];
          _cutter = Cutter();
          try {
            final f = await lib.export(p, side: p.moves ? _movie : _side, quality: _quality, place: _place, cutter: _cutter, onProgress: (v) => mounted ? setState(() => _progress = v) : null);
            if (f == null || _stop) {
              _stop = true;
              return f?.delete().ignore();
            }
            if (share) {
              files.add(XFile(f.path, mimeType: p.moves ? 'video/mp4' : 'image/jpeg'));
            } else {
              try {
                p.moves ? await Gal.putVideo(f.path, album: album) : await Gal.putImage(f.path, album: album);
              } finally {
                await f.delete().catchError((_) => f);
              }
            }
            ok++;
          } catch (e) {
            // One unreadable picture must not keep the others in; a full phone or a missing permission stops them all.
            if (e is GalException && e.type != GalExceptionType.unexpected && e.type != GalExceptionType.notSupportedFormat) rethrow;
            debugPrint('export ${p.id}: $e');
            trouble = e;
          }
          if (_stop) return;
          if (mounted) setState(() {});
        }
      }

      // Films in a row keep one notice between them: once the app is behind another, it may not raise a second.
      // It goes when the last one is done, not when the person comes back to share them.
      _moves ? await Phone.during(tr('Đang dựng phim'), all) : await all();
      if (_stop) {
        finishedLogged = true;
        analytics.logExportFinished(mediaKind: mediaKind, destination: destination, outcome: 'cancelled');
        return;
      }
      if (ok == 0 && trouble != null) throw trouble!;
      finishedLogged = true;
      analytics.logExportFinished(
        mediaKind: mediaKind,
        destination: destination,
        outcome: ok < widget.photos.length ? 'partial' : 'success',
      );
      if (share) await Phone.front();
      if (!mounted) return;
      Feel.clunk();
      closeRoom(context);
      if (share) {
        lent = true;
        final res = await SharePlus.instance.share(ShareParams(files: files, sharePositionOrigin: spot));
        if (res.status == ShareResultStatus.success) analytics.logShareHandoff(mediaKind: mediaKind);
        if (ok < widget.photos.length && host.mounted) say(host, '${widget.photos.length - ok} tấm không xuất được');
      } else if (host.mounted) {
        say(host, ok < widget.photos.length ? 'Đã lưu $ok tấm, ${widget.photos.length - ok} tấm không xuất được' : (ok == 1 ? (Platform.isIOS ? 'Đã lưu vào thư viện ảnh' : 'Đã lưu vào album RetroReel') : (Platform.isIOS ? 'Đã lưu $ok tấm vào thư viện ảnh' : 'Đã lưu $ok tấm vào album RetroReel')));
        countExport(host);
      }
    } on GalException catch (e) {
      if (!finishedLogged) analytics.logExportFinished(mediaKind: mediaKind, destination: destination, outcome: 'failed');
      _fail(e.type == GalExceptionType.notEnoughSpace ? 'Máy hết chỗ trống' : 'Chưa lưu được vào máy');
    } on Unsupported catch (e) {
      if (!finishedLogged) analytics.logExportFinished(mediaKind: mediaKind, destination: destination, outcome: 'failed');
      _fail(e.message);
    } catch (e) {
      debugPrint('export: $e');
      if (!finishedLogged) analytics.logExportFinished(mediaKind: mediaKind, destination: destination, outcome: 'failed');
      _fail('Xuất không thành công. Thử cỡ nhỏ hơn.');
    } finally {
      if (!lent) {
        for (final f in files) {
          File(f.path).delete().ignore();
        }
      }
      WakelockPlus.disable().ignore();
    }
  }

  void _fail(String t) {
    if (mounted) {
      setState(() => _progress = null);
      closeRoom(context);
    }
    if (widget.host.mounted) say(widget.host, t);
  }

  @override
  Widget build(BuildContext context) {
    if (_progress != null) {
      final n = widget.photos.length;
      return PopScope(
          canPop: false,
          child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_moves ? '${(_progress! * 100).round()}%' : 'Đang in', style: T.display),
                const SizedBox(height: 14),
                LinearProgressIndicator(value: _moves ? _progress : (n > 1 ? _at / n : null), minHeight: 5),
                const SizedBox(height: 14),
                Text('${n > 1 ? 'Tấm ${(_at + 1).clamp(1, n)} trên $n. ' : ''}${_moves ? (Platform.isAndroid ? 'Bạn cứ dùng ứng dụng khác, RetroReel làm tiếp phía sau.' : 'Giữ ứng dụng mở cho tới khi xong.') : ''}', style: T.body),
                Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                        onPressed: () {
                          _stop = true;
                          _cutter?.cancel();
                          closeRoom(context);
                        },
                        child: const Text('Hủy'))),
              ])));
    }
    return SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(widget.photos.length == 1 ? 'Xuất' : 'Xuất ${widget.photos.length} tấm', style: T.title)),
      const SizedBox(height: 10),
      if (_moves) ...[
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(_stills ? 'Video' : 'Độ phân giải', style: T.strong)),
        Chips<int>(items: _movieSides, value: _movie, padding: const EdgeInsets.symmetric(horizontal: 20), label: (v) => const {854: '480p', 1280: '720p', 1920: '1080p'}[v]!, onTap: (v) => setState(() => _movie = v)),
      ],
      if (_stills) ...[
        Padding(padding: EdgeInsetsDirectional.fromSTEB(20, _moves ? 8 : 0, 20, 0), child: Text(_moves ? 'Ảnh' : 'Cạnh dài', style: T.strong)),
        Chips<int>(items: _photoSides, value: _side, padding: const EdgeInsets.symmetric(horizontal: 20), label: (v) => v == 8192 ? 'Nguyên cỡ' : '$v px', onTap: (v) => setState(() => _side = v)),
        Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 0), child: Text('Chất lượng JPG', style: T.strong)),
        Ring(label: 'Chất lượng JPG', value: _quality + .0, min: 60, max: 100, zero: 95, show: (v) => '${v.round()}', onChanged: (v) => setState(() => _quality = v.round())),
      ],
      if (widget.photos.any((p) => p.place != null)) SwitchListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 20), title: const Text('Kèm vị trí chụp', style: T.strong), value: _place, onChanged: (v) => setState(() => _place = v)),
      Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 20),
          child: Row(children: [
            Expanded(child: FilledButton(onPressed: () => _go(share: false), child: const Snug('Lưu vào máy', centered: true))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(onPressed: () => _go(share: true), child: const Snug('Chia sẻ', centered: true))),
          ])),
    ]));
  }
}
