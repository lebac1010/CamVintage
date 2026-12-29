import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:video_player/video_player.dart';

import '../domain/board.dart';
import '../engine/reel.dart';
import 'words.dart';

/// Preview sound: the very same mix the export will carry, played from a scratch file.
class Sound {
  VideoPlayerController? _c;
  Directory? _dir;
  Future<File?>? _mix;
  int _turn = 0;
  bool _closed = false;

  Future<void> play(Board b, String Function(String) pathOf, double at) async {
    final turn = ++_turn;
    if (_c == null) {
      final sw = Stopwatch()..start();
      // Pausing or looping while the mix is still being made waits for that mix, never starts a second.
      final wav = await (_mix ??= mix(b, pathOf));
      if (wav == null || turn != _turn || _closed) return;
      final c = VideoPlayerController.file(wav, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      try {
        await c.initialize();
      } catch (_) {
        c.dispose().ignore();
        rethrow;
      }
      if (turn != _turn || _closed) return c.dispose();
      _c = c;
      at = (at + sw.elapsedMicroseconds / 1e6) % b.seconds;
    }
    final c = _c!;
    await c.seekTo(Duration(microseconds: (at * 1e6).round()));
    if (turn == _turn && !_closed) await c.play();
  }

  /// Each mix has a folder of its own: an outdated one may still be writing.
  @visibleForTesting
  Future<File?> mix(Board b, String Function(String) pathOf) async {
    final cues = Mixer.cuesOf(b, pathOf);
    if (cues.isEmpty) return null;
    final before = _dir;
    final dir = _dir = await Directory.systemTemp.createTemp('hien_snd');
    before?.delete(recursive: true).ignore();
    try {
      final pcm = await Mixer.render(cues, b.seconds, dir);
      if (pcm == null) return null;
      final wav = await Mixer.wavFile(pcm, '${dir.path}/mix.wav');
      await pcm.delete();
      return wav;
    } catch (_) {
      if (_closed || _dir != dir) return null; // thrown away while it was being made
      _mix = null;
      rethrow;
    } finally {
      if (_closed || _dir != dir) dir.delete(recursive: true).ignore();
    }
  }

  Future<void> pause() async {
    _turn++;
    await _c?.pause();
  }

  /// The cut changed; the old mix is worthless.
  void spoil() {
    _turn++;
    _c?.dispose();
    _c = null;
    _mix = null;
  }

  void close() {
    _closed = true;
    spoil();
    _dir?.delete(recursive: true).ignore();
  }
}

/// Plays a board frame by frame with the export engine.
class Playhead extends ChangeNotifier {
  Playhead(this._board, this.pathOf, TickerProvider v, {int side = 720}) : projector = Projector(pathOf, side: side, ratio: _board.ratio) {
    _ticker = v.createTicker(_tick);
    _life = AppLifecycleListener(onHide: pause);
    seek(0);
  }

  /// Pictures stop while the app is away and sound does not, so both stop.
  late final AppLifecycleListener _life;
  final String Function(String) pathOf;
  final Projector projector;
  final sound = Sound();
  late final Ticker _ticker;
  Board _board;
  double t = 0;
  double _from = 0;
  bool _loading = false, _again = false, _dead = false;
  Object? error;

  Board get board => _board;
  bool get playing => _ticker.isActive;
  (int, double) get at => _board.at(t);
  Scene get scene => _board.scenes[at.$1];

  /// What to draw: at a cut the old scene stays up until every picture of the new one is there.
  Scene get shown {
    if (_held == null || error != null || projector.holds(scene)) _held = scene;
    return _held!;
  }

  Scene? _held;

  void update(Board b, {bool sound = true}) {
    _board = b;
    projector.ratio = b.ratio;
    t = t.clamp(0, b.seconds);
    if (sound) {
      final was = playing;
      if (was) pause();
      this.sound.spoil();
    }
    _show();
  }

  void play() {
    if (_dead || playing) return;
    if (t >= _board.seconds - .03) t = 0;
    _from = t;
    _ticker.start();
    sound.play(_board, pathOf, t).catchError((Object e) => debugPrint('preview sound: $e'));
    notifyListeners();
  }

  void pause() {
    if (!playing) return;
    _ticker.stop();
    sound.pause();
    notifyListeners();
  }

  void toggle() => playing ? pause() : play();

  void seek(double x) {
    if (playing) pause();
    t = x.clamp(0, _board.seconds);
    _show();
  }

  void _tick(Duration d) {
    final next = _from + d.inMicroseconds / 1e6;
    if (next >= _board.seconds) {
      _ticker.stop();
      sound.pause();
      t = 0;
      _show();
      play();
      return;
    }
    t = next;
    _show();
  }

  /// One frame in flight at a time; late requests collapse into the newest.
  Future<void> _show() async {
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    do {
      _again = false;
      final (i, local) = _board.at(t);
      try {
        final s = _board.scenes[i];
        final next = playing && _board.scenes.length > 1 && s.seconds - local < 1.2 ? _board.scenes[(i + 1) % _board.scenes.length] : null;
        await projector.ready(s, local, keep: _held, next: next);
        error = null;
      } catch (e) {
        error = e;
      }
      if (_dead) return;
      notifyListeners();
    } while (_again);
    _loading = false;
  }

  @override
  void dispose() {
    _dead = true;
    _life.dispose();
    _ticker.dispose();
    sound.close();
    projector.close();
    super.dispose();
  }
}

class BoardPainter extends CustomPainter {
  BoardPainter(this.head) : super(repaint: head);
  final Playhead head;
  @override
  void paint(Canvas canvas, Size size) => head.projector.paint(canvas, size, head.shown, time: head.t);
  @override
  bool shouldRepaint(BoardPainter o) => o.head != head;
}

/// Tap to play or pause.
class ReelView extends StatefulWidget {
  const ReelView({super.key, required this.board, required this.pathOf, this.auto = true});
  final Board board;
  final String Function(String) pathOf;
  final bool auto;
  @override
  State<ReelView> createState() => _ReelViewState();
}

class _ReelViewState extends State<ReelView> with SingleTickerProviderStateMixin {
  late final head = Playhead(widget.board, widget.pathOf, this);
  @override
  void initState() {
    super.initState();
    if (widget.auto) head.play();
  }

  /// Stops while a sheet or another room lies on top: an export needs the graphics chip to itself.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) WidgetsBinding.instance.addPostFrameCallback((_) => head.pause());
  }

  @override
  void didUpdateWidget(ReelView old) {
    super.didUpdateWidget(old);
    if (!identical(old.board, widget.board)) head.update(widget.board);
  }

  @override
  void dispose() {
    head.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      label: tr('Phát hoặc dừng video'),
      child: GestureDetector(
          onTap: head.toggle,
          child: AspectRatio(
              aspectRatio: widget.board.ratio,
              child: Stack(fit: StackFit.expand, children: [
                RepaintBoundary(child: CustomPaint(painter: BoardPainter(head))),
                ListenableBuilder(
                    listenable: head,
                    builder: (_, _) => head.error != null
                        ? const Center(child: Padding(padding: EdgeInsets.all(12), child: Text('Không phát được video này', textAlign: TextAlign.center)))
                        : IgnorePointer(
                            child: AnimatedOpacity(
                                opacity: head.playing ? 0 : 1,
                                duration: const Duration(milliseconds: 180),
                                child: const Center(child: Icon(Icons.play_arrow_rounded, size: 72, color: Colors.white, shadows: [Shadow(blurRadius: 24)]))))),
              ]))));
}
