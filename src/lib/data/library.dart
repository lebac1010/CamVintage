import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'phone.dart';
import '../domain/board.dart';
import '../domain/clip.dart';
import '../domain/edit.dart';
import '../domain/film.dart';
import '../engine/lab.dart';
import '../engine/reel.dart';
import '../ui/words.dart' show tr;

enum Kind {
  photo('Ảnh'),
  video('Video'),
  montage('Bản dựng'),
  collage('Ảnh ghép');

  const Kind(this.label);
  final String label;
}

class Unsupported implements Exception {
  const Unsupported(this.message);
  final String message;
  @override
  String toString() => message;
}

class Photo {
  const Photo({required this.id, required this.file, required this.taken, this.edit = Edit.empty, this.loved = false, this.roll, this.rev = 0, this.aspect = 1,
      this.kind = Kind.photo, this.clip, this.board, this.posted = false, this.place, this.source = 1, this.shot});
  final String id, file;
  /// When it came onto the light table.
  final DateTime taken;

  /// When it was taken, for pictures brought in from elsewhere that say so.
  final DateTime? shot;
  DateTime get when => shot ?? taken;
  final Edit edit;
  final bool loved, posted;

  /// Set while the picture still sits, unseen, on a sealed roll.
  final String? roll;
  final int rev;

  /// Shape of the finished picture, and of the untouched original.
  final double aspect, source;
  final Kind kind;
  final Cut? clip;
  final Board? board;
  final (double, double)? place;
  bool get latent => roll != null;
  bool get isBoard => board != null;
  bool get moves => kind == Kind.video || kind == Kind.montage;
  bool get edited => isBoard || !edit.isEmpty || (clip != null && (clip!.paces.isNotEmpty || clip!.reverse || clip!.bounce || clip!.volume != 1 || clip!.start > 0 || clip!.end < clip!.length));
  double get seconds => board?.seconds ?? clip?.duration ?? 0;
  Media get media => Media(file, edit: edit, clip: clip, aspect: aspect, at: when);

  Photo copy({Edit? edit, bool? loved, bool develop = false, int? rev, double? aspect, Cut? clip, Board? board, bool? posted, (double, double)? place}) => Photo(
      id: id, file: file, taken: taken, edit: edit ?? this.edit, loved: loved ?? this.loved, roll: develop ? null : roll, rev: rev ?? this.rev, aspect: aspect ?? this.aspect,
      kind: kind, clip: clip ?? this.clip, board: board ?? this.board, posted: posted ?? this.posted, place: place ?? this.place, source: source, shot: shot);
  Map<String, Object?> toJson() => {
        'id': id, 'file': file, 'at': taken.millisecondsSinceEpoch, 'edit': edit.toJson(), if (loved) 'loved': true, if (roll != null) 'roll': roll, 'rev': rev, 'asp': aspect,
        'src': source, if (kind != Kind.photo) 'kind': kind.name, if (clip != null) 'clip': clip!.toJson(), if (board != null) 'board': board!.toJson(),
        if (posted) 'posted': true, if (place != null) 'place': [place!.$1, place!.$2], if (shot != null) 'shot': shot!.millisecondsSinceEpoch,
      };
  static Photo from(Map j) => Photo(
      id: j['id'] as String,
      file: j['file'] as String,
      taken: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      edit: Edit.from(j['edit'] as Map),
      loved: j['loved'] == true,
      roll: j['roll'] as String?,
      rev: (j['rev'] as int?) ?? 0,
      aspect: (j['asp'] as num?)?.toDouble() ?? 1,
      source: (j['src'] as num?)?.toDouble() ?? 1,
      kind: Kind.values.asNameMap()[j['kind']] ?? Kind.photo,
      clip: j['clip'] == null ? null : Cut.from(j['clip'] as Map),
      board: j['board'] == null ? null : Board.from(j['board'] as Map),
      posted: j['posted'] == true,
      shot: j['shot'] is int ? DateTime.fromMillisecondsSinceEpoch(j['shot'] as int) : null,
      place: j['place'] == null ? null : (((j['place'] as List)[0] as num) + .0, ((j['place'] as List)[1] as num) + .0));
}

class Recipe {
  const Recipe(this.name, this.edit, this.color);
  final String name;
  final Edit edit;
  final int color;
  Map<String, Object?> toJson() => {'name': name, 'edit': edit.toJson(), 'color': color};
  static Recipe from(Map j) => Recipe(j['name'] as String, Edit.from(j['edit'] as Map), j['color'] as int);
}

class Prefs {
  bool haptics = true, sealed = false, cameraFirst = false, calm = false, welcomed = false, geotag = false, sharePlace = false, badges = true, bigShutter = false, faces = true;
  String tongue = 'en'; // 'phone' follows the phone
  int light = 0, prompted = 0;
  int reviewPrefsVersion = 1, reviewMilestoneCount = 0;
  bool hasSuccessfulLocalExport = false;
  int? reviewLastAttemptAt, reviewRequestedAt;
  int quality = 95, longSide = 4096, movieSide = 1920;
  String film = 'via-he';
  List<String> lovedFilms = [], recentFilms = [], filmOrder = [], hiddenFamilies = [], toolOrder = [];

  /// Weeks whose prompt has been answered.
  List<int> answers = [];
  Map<String, Object?> toJson() => {
        'haptics': haptics, 'sealed': sealed, 'cameraFirst': cameraFirst, 'calm': calm, 'welcomed': welcomed,
        'quality': quality, 'longSide': longSide, 'movieSide': movieSide, 'film': film, 'lovedFilms': lovedFilms,
        'recentFilms': recentFilms, 'filmOrder': filmOrder, 'hiddenFamilies': hiddenFamilies, 'toolOrder': toolOrder, 'answers': answers,
        'geotag': geotag, 'sharePlace': sharePlace, 'badges': badges, 'bigShutter': bigShutter, 'faces': faces, 'tongue': tongue, 'light': light, 'prompted': prompted,
        'reviewPrefsVersion': reviewPrefsVersion, 'reviewMilestoneCount': reviewMilestoneCount, 'hasSuccessfulLocalExport': hasSuccessfulLocalExport,
        'reviewLastAttemptAt': reviewLastAttemptAt, 'reviewRequestedAt': reviewRequestedAt,
      };
  void read(Map j) {
    bool b(String k, bool d) => j[k] is bool ? j[k] as bool : d;
    haptics = b('haptics', true);
    sealed = b('sealed', false);
    cameraFirst = b('cameraFirst', false);
    calm = b('calm', false);
    welcomed = b('welcomed', false);
    quality = (j['quality'] as int?) ?? 95;
    longSide = (j['longSide'] as int?) ?? 4096;
    movieSide = (j['movieSide'] as int?) ?? 1920;
    film = j['film'] == '' ? '' : (Film.byId(j['film'] as String?)?.id ?? 'via-he');
    List<String> l(String k) => ((j[k] as List?) ?? const []).cast<String>().toList();
    lovedFilms = l('lovedFilms');
    recentFilms = l('recentFilms');
    filmOrder = l('filmOrder');
    hiddenFamilies = l('hiddenFamilies');
    toolOrder = l('toolOrder');
    answers = [...((j['answers'] as List?) ?? const []).whereType<int>()];
    bigShutter = b('bigShutter', false);
    faces = b('faces', true);
    tongue = j['tongue'] as String? ?? 'en';
    geotag = b('geotag', false);
    sharePlace = b('sharePlace', false);
    badges = b('badges', true);
    light = ((j['light'] as int?) ?? 0).clamp(0, 2);
    prompted = (j['prompted'] as int?) ?? 0;
    final revVer = (j['reviewPrefsVersion'] as int?) ?? 0;
    reviewPrefsVersion = 1;
    if (revVer >= 1) {
      reviewMilestoneCount = ((j['reviewMilestoneCount'] as int?) ?? 0).clamp(0, 2);
      hasSuccessfulLocalExport = b('hasSuccessfulLocalExport', false);
      reviewLastAttemptAt = j['reviewLastAttemptAt'] as int?;
      reviewRequestedAt = j['reviewRequestedAt'] as int?;
    } else {
      // Migrate legacy `prompted` counter into the Review-first state machine.
      reviewMilestoneCount = prompted > 0 ? prompted.clamp(0, 2) : (prompted < 0 ? 1 : 0);
      hasSuccessfulLocalExport = prompted > 0;
      reviewLastAttemptAt = null;
      reviewRequestedAt = null;
    }
  }
}

/// Single source of truth. Everything lives in the app's own folder; no account, no server.
class Library extends ChangeNotifier {
  Library(this.root);
  final Directory root;
  static const rollLength = 12;

  List<Photo> _photos = [];
  List<Recipe> recipes = [];

  /// A few pages already written, so the recipe book shows what it is for.
  void firstPages() {
    if (recipes.isNotEmpty || _photos.isNotEmpty) return;
    recipes = const [
      Recipe('Chiều hè', Edit(film: 'xoai', strength: .85, values: {Tool.exposure: .08, Tool.fade: .15, Tool.halation: .25}), 0xFFF08A2C),
      Recipe('Phố đêm', Edit(film: 'neon', values: {Tool.contrast: .12, Tool.grain: .35, Tool.vignette: .3}), 0xFF2C7BE0),
      Recipe('Báo cũ', Edit(film: 'than', values: {Tool.grain: .5, Tool.fade: .3, Tool.clarity: .2}), 0xFF8A7B6E),
    ];
    touch();
  }
  final prefs = Prefs();
  Edit? clipboard;
  int _seq = 0;

  /// Files of pictures thrown away while a board still showed them. Without this list [_strays] would bring them back.
  Set<String> _gone = {};
  Future<void> _tail = Future.value();
  bool _canBackUpIndex = false;

  List<Photo> get photos => [for (final p in _photos) if (!p.latent) p];
  List<Photo> get latent => [for (final p in _photos) if (p.latent) p];
  Photo? byId(String id) {
    for (final p in _photos) {
      if (p.id == id) return p;
    }
    return null;
  }

  File get _index => File('${root.path}/library.json');
  File get _backup => File('${_index.path}.bak');
  String pathOf(String name) => '${root.path}/$name';
  String sourceOf(Photo p) => pathOf(p.edit.healed ?? p.file);
  File thumb(Photo p) => File(pathOf('thumb_${p.id}_${p.rev}.png'));

  Future<void> load() async {
    await root.create(recursive: true);
    _canBackUpIndex = false;
    var lost = false, torn = false;
    // One entry that makes no sense must not take the others with it.
    List<X> each<X>(Object? l, X Function(Map) read) => [
          for (final x in l as List)
            ?() {
              try {
                return read(x as Map);
              } catch (e) {
                debugPrint('library entry: $e');
                lost = torn = true;
                return null;
              }
            }(),
        ];
    for (final f in [_index, _backup]) {
      if (!await f.exists()) continue;
      try {
        final text = await f.readAsString(), j = jsonDecode(text) as Map;
        _photos = each(j['photos'], Photo.from);
        recipes = each(j['recipes'], Recipe.from);
        prefs.read(j['prefs'] as Map);
        _gone = {...((j['gone'] as List?) ?? const []).whereType<String>()};
        // The next save would drop what could not be read: a copy is kept.
        if (torn) await _setAside(f);
        if (f.path == _index.path && !lost) {
          _canBackUpIndex = true;
          unawaited(_sweep(text));
        }
        break;
      } catch (e) {
        debugPrint('library index unreadable: $e');
        lost = true;
        // Never write over an index that could not be read: someone may still rescue it.
        await _setAside(f);
      }
    }
    notifyListeners();
    if (lost) prefs.welcomed = true;
    unawaited(_rescue(await _strays(sure: !lost)) // Looked for before anything new can arrive.
        .whenComplete(_mend));
  }

  Future<void> _setAside(File f) => f.copy('${f.path}.${DateTime.now().millisecondsSinceEpoch}.broken').then<void>((_) {}, onError: (_) {});

  /// Whole or not at all: what stood there before is only replaced by something finished.
  static Future<void> put(File f, String text) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
  }

  static final _original = RegExp(r'^photo_(\d+_\d+)\.(?!(?:.*\.)?part$)');

  /// Originals in the folder that no entry, board or draft names: the index was damaged, or the app was ended
  /// between storing a shot and writing it down.
  /// What was thrown away is not brought back; when the index can be trusted ([sure]) and nothing shows it any more, it goes for good.
  Future<List<String>> _strays({required bool sure}) async {
    try {
      final known = {
        for (final p in _photos) ...[p.file, ...?p.board?.media.map((m) => m.file)],
        ...?(await laidBoard())?.$1.media.map((m) => m.file),
      };
      if (sure) {
        for (final n in _gone.difference(known)) {
          try {
            if (await File(pathOf(n)).exists()) await File(pathOf(n)).delete();
            _gone.remove(n);
          } catch (e) {
            debugPrint('gone $n: $e');
          }
        }
      }
      known.addAll(_gone);
      return [
        await for (final f in root.list())
          if (f is File && _original.hasMatch(f.uri.pathSegments.last) && !known.contains(f.uri.pathSegments.last)) f.uri.pathSegments.last,
      ]..sort();
    } catch (e) {
      debugPrint('strays: $e');
      return const [];
    }
  }

  /// Puts them back on the light table, unedited, where their time says they belong.
  Future<void> _rescue(List<String> strays) async {
    for (final n in strays) {
      final id = _original.firstMatch(n)![1]!;
      try {
        final p = await _read(id, n, at: DateTime.fromMicrosecondsSinceEpoch(int.parse(id.split('_').first)));
        if (byId(id) != null) continue;
        final at = _photos.indexWhere((x) => x.taken.isBefore(p.taken));
        _photos.insert(at < 0 ? _photos.length : at, p);
        touch();
      } catch (e) {
        debugPrint('rescue $n: $e');
      }
    }
  }

  /// Removes retouched copies once the current index, its backup, and drafts no longer reference them.
  Future<void> _sweep(String index) async {
    try {
      final files = await root.list().where((f) => f is File).cast<File>().toList();
      final said = StringBuffer(index);
      for (final f in files) {
        if (f.path == _backup.path || f.uri.pathSegments.last.startsWith('draft_')) {
          said.write(await f.readAsString());
        }
      }
      final all = said.toString();
      for (final f in files) {
        final n = f.uri.pathSegments.last;
        if (n.startsWith('heal_') && !all.contains(n)) await f.delete();
      }
    } catch (e) {
      debugPrint('sweep: $e');
    }
  }

  /// Redraws thumbnails lost when the app was killed between two writes.
  Future<void> _mend() async {
    for (final p in [..._photos]) {
      if (await thumb(p).exists()) continue;
      try {
        final next = await _thumbnail(p);
        if (identical(byId(p.id), p)) {
          _swap(next);
          touch();
        }
      } catch (e) {
        debugPrint('thumb ${p.id}: $e');
      }
    }
  }

  /// Writes to a temp file, keeps the last good copy, then swaps. Calls are queued.
  Future<void> save() {
    final data = jsonEncode({'v': 1, 'photos': [for (final p in _photos) p.toJson()], 'recipes': [for (final r in recipes) r.toJson()], 'prefs': prefs.toJson(), if (_gone.isNotEmpty) 'gone': [..._gone]});
    return _tail = _tail.catchError((_) {}).then((_) async {
      final tmp = File('${_index.path}.tmp');
      await tmp.writeAsString(data, flush: true);
      if (_canBackUpIndex && await _index.exists()) {
        final backup = await _index.copy('${_backup.path}.tmp');
        await backup.rename(_backup.path);
      }
      await tmp.rename(_index.path);
      _canBackUpIndex = true;
    });
  }

  void touch() {
    notifyListeners();
    save().then((_) {}, onError: (Object e) => debugPrint('index: $e')); // Written again with the next change.
  }

  /// For work that must not be lost: done only once it is on disk.
  Future<void> _keep() {
    notifyListeners();
    return save();
  }

  /// A board that was open when the app went away. Its name makes [_sweep] respect the pictures in it.
  File get _table => File(pathOf('draft_board.json'));
  Future<void> _laying = Future.value();
  Future<void> layBoard(Board? b, [String? id]) => _laying = _laying.then((_) async {
        try {
          if (b != null) {
            await put(_table, jsonEncode({'id': id, 'board': b.toJson()}));
          } else if (await _table.exists()) {
            await _table.delete();
          }
        } catch (e) {
          debugPrint('board draft: $e');
        }
      });
  Future<(Board, String?)?> laidBoard() async {
    try {
      if (!await _table.exists()) return null;
      final j = jsonDecode(await _table.readAsString()) as Map;
      return (Board.from(j['board'] as Map), j['id'] as String?);
    } catch (_) {
      return null;
    }
  }

  static const raws = {'dng', 'cr2', 'cr3', 'nef', 'nrw', 'arw', 'orf', 'rw2', 'raf', 'pef', 'srw', 'sr2', 'x3f'};
  static const movies = {'mp4', 'mov', 'm4v', '3gp', '3g2', 'mkv', 'webm'};
  static String extOf(String path) {
    final n = path.split(RegExp(r'[/\\]')).last, dot = n.lastIndexOf('.');
    return dot < 0 || n.length - dot > 6 ? '' : n.substring(dot + 1).toLowerCase();
  }

  String _newId() => '${DateTime.now().microsecondsSinceEpoch}_${_seq++}';

  /// Looks into a file already in our folder and makes its entry and thumbnail.
  Future<Photo> _read(String id, String file, {bool own = false, Edit edit = Edit.empty, bool sealed = false, Cut? clip, (double, double)? place, DateTime? at, DateTime? shot}) async {
    final video = movies.contains(extOf(file));
    var aspect = 1.0;
    if (video) {
      final p = await Codecs.I.probe(pathOf(file));
      if (p.seconds <= 0) throw const Unsupported('Video này không có độ dài.');
      clip ??= Cut(end: p.seconds, length: p.seconds);
      clip = Cut(start: clip.start.clamp(0, p.seconds), end: clip.end.clamp(0, p.seconds), length: p.seconds, paces: clip.paces, reverse: clip.reverse, bounce: clip.bounce, smooth: clip.smooth, volume: clip.volume);
      aspect = p.size.aspectRatio;
    }
    final p = Photo(id: id, file: file, taken: at ?? DateTime.now(), shot: shot ?? await Phone.taken(pathOf(file)), edit: edit, roll: sealed ? 'roll' : null, kind: video ? Kind.video : Kind.photo, clip: video ? clip : null, place: place, source: aspect);
    try {
      return await _thumbnail(p);
    } catch (e) {
      // No room even for the thumbnail, or the decoder was taken away because the app was being left: [_mend] draws it another day.
      if (!own || !(video || e is FileSystemException)) rethrow;
      debugPrint('thumb $id: $e');
      return p;
    }
  }

  /// Takes a file in. [own] ones come from our camera and exist nowhere else: they are moved, not copied, so a full
  /// phone still keeps them, and they stay even when the index cannot be written just now.
  Future<Photo> add(String path, {bool own = false, Edit edit = Edit.empty, bool sealed = false, Cut? clip, (double, double)? place, DateTime? shot}) async {
    final ext = extOf(path);
    if (raws.contains(ext)) throw Unsupported('Chưa đọc được tệp RAW .$ext. Hãy xuất sang JPG hoặc HEIC trước.');
    final id = _newId();
    final file = 'photo_$id.${ext.isEmpty ? 'jpg' : ext}';
    Photo? p;
    try {
      await _bring(path, file, own);
      p = await _read(id, file, own: own, edit: edit, sealed: sealed, clip: clip, place: place, shot: shot);
      _photos.insert(0, p);
      try {
        await _keep();
      } on FileSystemException catch (e) {
        if (!own) rethrow;
        debugPrint('index: $e'); // Written again with the next change; until then [_strays] would find the file.
      }
      return p;
    } catch (e) {
      _photos.removeWhere((x) => x.id == id);
      notifyListeners();
      // Our own shot, and nothing wrong with it: it stays in the folder, and the next start puts it on the table.
      if (!own || e is Unsupported) File(pathOf(file)).delete().ignore();
      if (p != null) thumb(p).delete().ignore();
      if (e is Unsupported || e is FileSystemException) rethrow;
      throw const Unsupported('Không đọc được tệp này.');
    }
  }

  /// Under another name until it is whole, so half a copy is never taken for a picture.
  Future<void> _bring(String path, String file, bool own) async {
    if (own) {
      try {
        await File(path).rename(pathOf(file));
        return;
      } on FileSystemException catch (_) {} // Kept on another volume: copied after all.
    }
    final half = File(pathOf('$file.part'));
    try {
      await File(path).copy(half.path);
      await half.rename(pathOf(file));
    } catch (_) {
      half.delete().ignore();
      rethrow;
    }
  }

  Future<Photo> addBoard(Board b) async {
    final id = _newId();
    final p = await _thumbnail(Photo(id: id, file: '', taken: DateTime.now(), kind: b.movie ? Kind.montage : Kind.collage, board: b));
    _photos.insert(0, p);
    try {
      await _keep();
    } catch (_) {
      // Told that it failed, the person tries again: that must not leave two.
      _photos.removeWhere((x) => x.id == id);
      notifyListeners();
      thumb(p).delete().ignore();
      rethrow;
    }
    return p;
  }

  Future<void> commitBoard(String id, Board b) async {
    await _redo(id, (p) => p.copy(board: b));
  }

  Future<void> _line = Future.value();

  /// Changes a photo and its thumbnail, one at a time. What else happened to it meanwhile (a heart, a post) stays.
  Future<void> _redo(String id, Photo Function(Photo) change) {
    final turn = _line.then((_) async {
      final p = byId(id);
      if (p == null) return;
      final made = await _thumbnail(change(p));
      final now = byId(id);
      if (now == null) {
        await thumb(made).delete(); // thrown away meanwhile
        return;
      }
      _swap(change(now).copy(rev: made.rev, aspect: made.aspect));
      await _keep();
    });
    _line = turn.catchError((_) {});
    return turn;
  }

  /// One finished still: the picture itself, a video's first frame, or a board's first scene.
  Future<ui.Image> still(Photo p, {required int side}) async {
    if (p.board case final b?) {
      final pj = Projector(pathOf, side: side, ratio: b.ratio);
      try {
        await pj.ready(b.scenes.first, 0);
        final s = evenSize(b.ratio, side), r = ui.PictureRecorder();
        pj.paint(ui.Canvas(r), s, b.scenes.first, ratio: b.ratio);
        final pic = r.endRecording();
        final im = await pic.toImage(s.width.toInt(), s.height.toInt());
        pic.dispose();
        return im;
      } finally {
        await pj.close();
      }
    }
    Plate plate;
    if (p.clip case final c?) {
      final id = await Codecs.I.open(sourceOf(p), side);
      try {
        plate = await Lab.I.fromImage(await Codecs.I.frame(id, c.sourceAt(0)));
      } finally {
        await Codecs.I.close(id);
      }
    } else {
      plate = await Lab.I.open(sourceOf(p), longSide: (side * 1.5).round());
    }
    try {
      return await Lab.I.render(plate, p.edit, longSide: side + .0, date: p.when);
    } finally {
      plate.dispose();
    }
  }

  Future<Photo> _thumbnail(Photo p) async {
    final im = await still(p, side: 480);
    final b = await im.toByteData(format: ui.ImageByteFormat.png);
    final next = p.copy(rev: p.rev + 1, aspect: im.width / im.height);
    im.dispose();
    await thumb(next).writeAsBytes(b!.buffer.asUint8List());
    final old = thumb(p);
    if (await old.exists()) await old.delete();
    return next;
  }

  void _swap(Photo p) {
    final i = _photos.indexWhere((x) => x.id == p.id);
    if (i >= 0) _photos[i] = p;
  }

  Future<void> commit(String id, Edit e, {Cut? clip}) => _redo(id, (p) => p.copy(edit: e, clip: clip));

  /// Where it was taken, when that is known only after the picture is safe.
  void locate(String id, (double, double)? place) {
    final p = byId(id);
    if (p == null || place == null) return;
    _swap(p.copy(place: place));
    touch();
  }

  void love(String id) {
    final p = byId(id);
    if (p == null) return;
    _swap(p.copy(loved: !p.loved));
    touch();
  }

  /// These left for a social app; [week] when they answer that week's prompt.
  void sent(List<String> ids, {int? week}) {
    for (final id in ids) {
      final p = byId(id);
      if (p != null && !p.posted) _swap(p.copy(posted: true));
    }
    if (week != null && !prefs.answers.contains(week)) prefs.answers = [...prefs.answers, week];
    touch();
  }

  /// A copy, with another [edit] when one is given.
  Future<Photo> duplicate(String id, {Edit? edit, Cut? clip}) async {
    final p = byId(id)!;
    if (p.board case final b?) return addBoard(b);
    return add(pathOf(p.file), edit: edit ?? p.edit, clip: clip ?? p.clip, place: p.place, shot: p.when);
  }

  Future<void> remove(Iterable<String> ids) async {
    final gone = [for (final id in ids) ?byId(id)];
    _photos.removeWhere((p) => gone.any((g) => g.id == p.id));
    _gone.addAll([for (final p in gone) if (p.file.isNotEmpty) p.file]);
    notifyListeners();
    var written = true;
    try {
      await save();
    } on FileSystemException catch (e) {
      debugPrint('index: $e');
      written = false; // A full phone: what is thrown away now makes the room to write it down after all.
    }
    // Boards point at originals; never pull a picture out from under one.
    final table = (await laidBoard())?.$1.media ?? const <Media>[];
    final held = {
      for (final m in table) ...[m.file, ?m.edit.healed],
      for (final p in _photos) ...[
        p.file,
        ?p.edit.healed, // "Lưu thành bản mới" shares the retouched copy of its original
        for (final m in p.board?.media ?? const <Media>[]) ...[m.file, ?m.edit.healed],
      ],
    };
    final names = await root.list().where((f) => f is File).map((f) => f.uri.pathSegments.last).toList();
    for (final p in gone) {
      final own = RegExp('_${p.id}[._]');
      for (final n in names) {
        if (!own.hasMatch(n) || held.contains(n)) continue;
        try {
          await File(pathOf(n)).delete();
          _gone.remove(n);
        } catch (_) {}
      }
    }
    if (!written) await save();
  }

  void develop(String id) {
    final p = byId(id);
    if (p == null) return;
    _swap(p.copy(develop: true));
    touch();
  }

  Future<String> storeHealed(String id, ui.Image im) async {
    final name = 'heal_${id}_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await File(pathOf(name)).writeAsBytes(await Lab.jpeg(im, quality: 97));
    return name;
  }

  /// Renders the finished file. Videos report progress and stop when [cutter] is cancelled.
  Future<File?> export(Photo p, {int? side, int? quality, bool? place, Cutter? cutter, void Function(double)? onProgress}) async {
    final dir = Directory('${Directory.systemTemp.path}/hien_export');
    await dir.create(recursive: true);
    // A new name every time: another app may still hold the right to read an earlier print, which had no place in it.
    final name = '${dir.path}/Hien_${_newId()}';
    if (p.moves) {
      final out = File('$name.mp4');
      const title = 'Đang dựng phim';
      var told = 0;
      return Phone.during(tr(title), () => (cutter ?? Cutter()).run(p.board ?? boardOf(p.media), pathOf, out, side: math.min(side ?? prefs.movieSide, 1920), at: p.isBoard ? null : p.when, place: (place ?? prefs.sharePlace) ? p.place : null, onProgress: (v) {
          onProgress?.call(v);
          final n = (v * 100).round();
          if (n < told + 4) return;
          told = n;
          Phone.work(tr(title), n);
        }));
    }
    final long = side ?? prefs.longSide;
    final im = p.isBoard ? await still(p, side: math.min(long, 3000)) : await () async {
      // A crop throws pixels away: open larger, so what is left still fills the size asked for.
      final kept = math.max(p.edit.crop.width, p.edit.crop.height).clamp(.25, 1.0);
      final plate = await Lab.I.open(sourceOf(p), longSide: math.min(8192, (long / kept).ceil()));
      try {
        return await Lab.I.render(plate, p.edit, longSide: long + .0, date: p.when);
      } finally {
        plate.dispose();
      }
    }();
    final bytes = await Lab.jpeg(im, quality: quality ?? prefs.quality, taken: p.when, place: (place ?? prefs.sharePlace) ? p.place : null);
    im.dispose();
    return File('$name.jpg').writeAsBytes(bytes);
  }

  void usedFilm(String id) {
    final base = Film.baseOf(id);
    prefs.recentFilms = [base, ...prefs.recentFilms.where((x) => x != base)].take(12).toList();
  }

  void replaceRecipe(Recipe old, Recipe next) {
    recipes = [for (final r in recipes) identical(r, old) ? next : r];
    touch();
  }

  void addRecipe(Recipe r) {
    recipes = [r, ...recipes];
    touch();
  }

  void removeRecipe(Recipe r) {
    recipes = [for (final x in recipes) if (!identical(x, r)) x];
    touch();
  }

  void reorderRecipe(int from, int to) {
    final l = [...recipes];
    l.insert(to, l.removeAt(from));
    recipes = l;
    touch();
  }
}
