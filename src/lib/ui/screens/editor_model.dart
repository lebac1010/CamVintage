import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../data/library.dart';
import '../../domain/board.dart';
import '../../domain/clip.dart';
import '../../domain/edit.dart';
import '../../engine/darkroom_math.dart';
import '../../engine/lab.dart';
import '../../engine/reel.dart';
import '../player.dart';

class Step {
  const Step(this.label, this.edit, this.clip);
  final String label;
  final Edit edit;
  final Cut? clip;
}

/// Holds one picture or video while it is being worked on. Every finished gesture is one step back.
class EditorModel extends ChangeNotifier {
  EditorModel(this.library, this.id, this.media, this.taken, TickerProvider v) {
    _steps.add(Step('Lúc mở', media.edit, media.clip));
    edit = media.edit;
    clip = media.clip;
    _ticker = v.createTicker(_tick);
    _life = AppLifecycleListener(onHide: pause);
    ready = _open();
  }

  /// Pictures stop while the app is away and sound does not, so both stop.
  late final AppLifecycleListener _life;
  final Library library;

  /// Null while editing a layer of a board.
  final String? id;
  final Media media;
  final DateTime taken;
  late Edit edit;
  Cut? clip;
  final _steps = <Step>[];
  int _at = 0;
  Plate? plate;
  ui.Image? mask;
  List<Stroke>? _masked;
  Reading? reading;
  bool compare = false, healing = false, _dead = false;
  String? trouble;
  late final Future<void> ready;
  final shader = Lab.I.newShader();
  int? _decoder;
  double fps = 30;

  bool get isVideo => clip != null;
  List<Step> get steps => List.unmodifiable(_steps);
  int get at => _at;
  bool get canUndo => _at > 0;
  bool get canRedo => _at < _steps.length - 1;
  bool get dirty => _at > 0;
  File get _draft => File(library.pathOf('draft_$id.json'));

  int _opens = 0;

  Future<void> _open() async {
    final turn = ++_opens; // Quick undo and redo across a retouch: only the newest picture counts.
    try {
      final path = library.pathOf(edit.healed ?? media.file);
      if (isVideo) {
        fps = (await Codecs.I.probe(path)).fps;
        final d = await Codecs.I.open(path, 960);
        if (_dead) return Codecs.I.close(d).ignore();
        _decoder = d;
        await _show();
      } else {
        final p = await Lab.I.open(path, longSide: 1800);
        if (_dead || turn != _opens) return p.dispose();
        final old = plate;
        plate = p;
        old?.dispose();
      }
      await _remask();
      if (plate != null && !_dead) reading ??= await Reading.of(plate!);
      trouble = null;
    } catch (e) {
      debugPrint('open: $e');
      if (turn != _opens) return;
      trouble = 'Không mở được tệp này';
    }
    _tell();
  }

  void _tell() => _dead ? null : notifyListeners();

  Future<void> _remask() async {
    if (identical(_masked, edit.strokes) || plate == null) return;
    final want = _masked = edit.strokes;
    final next = want.isEmpty ? null : await Lab.I.mask(want, plate!.size);
    if (_dead || !identical(_masked, want)) return next?.dispose();
    mask?.dispose();
    mask = next;
    _tell();
  }

  /// Live change while a finger is down; not yet a step.
  void live(Edit e, {Cut? clip}) {
    edit = e;
    if (clip != null) this.clip = clip;
    _tell();
  }

  void commit(String label, [Edit? e, Cut? c]) {
    final healed = edit.healed;
    if (e != null) edit = e;
    if (c != null) clip = c;
    final now = _steps[_at];
    if (identical(now.edit, edit) && identical(now.clip, clip)) return;
    if (jsonEncode(now.edit.toJson()) == jsonEncode(edit.toJson()) && jsonEncode(now.clip?.toJson()) == jsonEncode(clip?.toJson())) return _tell();
    _steps.removeRange(_at + 1, _steps.length);
    // Turning the same dial twice is one step.
    if (_at > 0 && now.label == label && label.startsWith('~')) {
      _steps[_at] = Step(label, edit, clip);
    } else {
      _steps.add(Step(label, edit, clip));
      _at++;
    }
    _after(healed, clipChanged: c != null);
  }

  void _after(String? healed, {bool clipChanged = false}) {
    if (edit.healed != healed) {
      _open();
    } else {
      _remask();
    }
    if (clipChanged) {
      pause(); // The sound has to be mixed anew.
      sound.spoil();
      t = t.clamp(0, clip!.duration);
      _show();
    }
    if (id != null) {
      final text = jsonEncode({'edit': edit.toJson(), if (clip != null) 'clip': clip!.toJson()});
      _drafting = _drafting.then((_) async {
        try {
          if (!_finished) await _draft.writeAsString(text);
        } catch (e) {
          debugPrint('draft: $e');
        }
      });
    }
    _tell();
  }

  void jump(int i) {
    if (i < 0 || i >= _steps.length || i == _at) return;
    final healed = edit.healed, before = clip;
    _at = i;
    edit = _steps[i].edit;
    clip = _steps[i].clip;
    _after(healed, clipChanged: !identical(before, clip));
  }

  void undo() => jump(_at - 1);
  void redo() => jump(_at + 1);

  /// Removes one step from the middle and keeps what came after it.
  void drop(int i) {
    if (i < 1 || i > _at) return;
    final (e, c) = _dropped(i);
    commit('Bỏ bước: ${_steps[i].label.replaceFirst('~', '')}', e, c);
  }

  (Edit, Cut?) _dropped(int i) {
    final a = _steps[i - 1], b = _steps[i];
    return (edit.without(a.edit, b.edit, caption: _follow(i)), identical(a.clip, b.clip) ? null : clip!.without(a.clip!, b.clip!));
  }

  /// Where the words added by step [i] stand now, or -1.
  int _follow(int i) {
    var l = _steps[i].edit.captions;
    if (l.length != _steps[i - 1].edit.captions.length + 1) return -1;
    var at = l.length - 1;
    String text(Caption c) => jsonEncode(c.toJson());
    for (final s in _steps.getRange(i + 1, _at + 1)) {
      final next = s.edit.captions, same = text(l[at]);
      if (at >= next.length || text(next[at]) != same) {
        final moved = next.indexWhere((c) => text(c) == same);
        if (moved >= 0) {
          at = moved;
        } else if (next.length != l.length) {
          return -1; // Taken away since.
        }
      }
      l = next;
    }
    return at;
  }

  /// A retouch cannot be taken out from under a later one that was painted on top of it.
  /// Nor is there anything to take out of a step that later ones have undone.
  bool droppable(int i) {
    if (_steps[i].edit.healed != _steps[i - 1].edit.healed && _steps[i].edit.healed != edit.healed) return false;
    final (e, c) = _dropped(i);
    return jsonEncode(e.toJson()) != jsonEncode(edit.toJson()) || (c != null && jsonEncode(c.toJson()) != jsonEncode(clip!.toJson()));
  }

  void hold(bool on) {
    compare = on;
    _tell();
  }

  /// Nothing was done here yet, not even undone.
  bool get fresh => _steps.length == 1;

  Future<bool> hasDraft() async => id != null && await _draft.exists();
  Future<void> restoreDraft() async {
    try {
      final j = jsonDecode(await _draft.readAsString()) as Map;
      commit('Khôi phục bản đang làm dở', Edit.from(j['edit'] as Map), j['clip'] == null ? null : Cut.from(j['clip'] as Map));
    } catch (_) {
      await dropDraft();
    }
  }

  Future<void> _drafting = Future.value();
  bool _finished = false;

  /// Nothing may write the draft back after this, or the next visit would offer stale work.
  Future<void> dropDraft({bool last = false}) async {
    if (last) _finished = true;
    await _drafting;
    try {
      if (id != null && await _draft.exists()) await _draft.delete();
    } catch (_) {}
  }

  Future<void> heal(List<List<Offset>> strokes, double radius) async {
    if (healing) return;
    healing = true;
    _tell();
    try {
      // Work on a large copy so the result still prints well.
      final big = await Lab.I.open(library.pathOf(edit.healed ?? media.file), longSide: 4096);
      final ui.Image im;
      try {
        im = await removeObject(big.image, strokes, radius);
      } finally {
        big.dispose();
      }
      final String name;
      try {
        name = await library.storeHealed(id ?? 'layer', im);
      } finally {
        im.dispose();
      }
      if (_dead) return;
      final before = edit.healed;
      edit = edit.copy(healed: name);
      _steps.removeRange(_at + 1, _steps.length);
      _steps.add(Step('Xóa vật thể', edit, clip));
      _at++;
      _after(before);
    } finally {
      healing = false;
      _tell();
    }
  }

  // ------------------------------------------------------------------- time

  final sound = Sound();
  late final Ticker _ticker;
  double t = 0, _from = 0;
  bool _loading = false, _again = false;
  bool get playing => _ticker.isActive;

  Future<void> _show() async {
    if (_decoder == null || clip == null) return;
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    do {
      _again = false;
      try {
        final next = await Lab.I.fromImage(await Codecs.I.frame(_decoder!, clip!.sourceAt(t)));
        if (_dead) return next.dispose();
        final old = plate;
        plate = next;
        old?.dispose();
        _tell();
      } catch (e) {
        debugPrint('frame: $e');
      }
    } while (_again && !_dead);
    _loading = false;
  }

  void seek(double x) {
    if (playing) pause();
    t = x.clamp(0, clip!.duration);
    _show();
  }

  void toggle() => playing ? pause() : play();
  void play() {
    if (t >= clip!.duration - .04) t = 0;
    _from = t;
    _ticker.start();
    if (clip!.volume > 0) {
      sound.play(boardOf(media.copy(clip: clip)), library.pathOf, t).catchError((Object e) => debugPrint('sound: $e'));
    }
    _tell();
  }

  void pause() {
    if (!playing) return;
    _ticker.stop();
    sound.pause();
    _tell();
  }

  void _tick(Duration d) {
    t = _from + d.inMicroseconds / 1e6;
    if (t >= clip!.duration) {
      pause();
      t = 0;
    }
    _show();
  }

  @override
  void dispose() {
    _dead = true;
    _life.dispose();
    _ticker.dispose();
    sound.close();
    if (_decoder case final d?) Codecs.I.close(d);
    plate?.dispose();
    mask?.dispose();
    shader.dispose();
    super.dispose();
  }
}
