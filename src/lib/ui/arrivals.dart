import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../data/library.dart';
import 'scope.dart';
import 'screens/camera.dart';
import 'screens/editor.dart';
import 'theme.dart';

/// Everything that can open the app besides its icon: shortcuts, and pictures from other apps.
abstract final class Arrivals {
  static const _phone = MethodChannel('hien/phone');

  static void listen(VoidCallback f) => _phone.setMethodCallHandler((c) async => c.method == 'arrived' ? f() : null);

  static Future<Map<String, Object?>?> take() async {
    try {
      return await _phone.invokeMapMethod<String, Object?>('arrival');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// [tab] switches the hub; [import] opens the picker on the light table.
  static Future<void> open(BuildContext c, Map<String, Object?> a, {required void Function(int) tab, required VoidCallback import}) async {
    // A shortcut leads somewhere else, so open rooms close first; one with unsaved work may refuse.
    if (const {'camera', 'import', 'post'}.contains(a['what']) && (!await _clear(c) || !c.mounted)) return;
    switch (a['what']) {
      case 'camera':
        await Navigator.push(c, Lift(const CameraRoom()));
      case 'import':
        tab(0);
        import();
      case 'post':
        tab(2);
      case 'files':
        tab(0);
        await _files(c, (a['files'] as List).cast<String>(), a['sent'] as int);
    }
  }

  /// Asks every open room to close the way the back button would. False when one stays.
  static Future<bool> _clear(BuildContext c) async {
    final nav = Navigator.of(c), hub = ModalRoute.of(c)!;
    while (!hub.isCurrent) {
      late Route<Object?> top;
      nav.popUntil((r) {
        top = r;
        return true;
      });
      nav.maybePop().ignore();
      // While its own question is on screen the room waits for an answer; after that it has a moment to go.
      for (var idle = 0; top.isActive; idle = top.isCurrent ? idle + 1 : 0) {
        if (idle > 30) return false;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (!c.mounted) return false;
      }
    }
    return true;
  }

  static Future<void> _files(BuildContext c, List<String> files, int sent) async {
    if (sent == 0) return; // Shared nothing but words.
    final lib = c.library, added = <Photo>[];
    String? trouble = files.length < sent ? 'Có tệp không đọc được.' : null;
    for (final f in files) {
      try {
        added.add(await lib.add(f));
      } on Unsupported catch (e) {
        trouble = e.message;
      } catch (e) {
        debugPrint('arrival: $e');
        trouble = 'Có tệp không chép được, có thể máy đã hết chỗ.';
        continue; // The file stays: on iOS the next visit tries it again.
      }
      File(f).delete().ignore();
    }
    if (!c.mounted) return;
    if (added.length == 1 && trouble == null) return unawaited(Navigator.push(c, Lift(EditorRoom(added.single.id))));
    say(c, [if (added.isNotEmpty) 'Đã đặt ${added.length} tấm lên bàn soi.', ?trouble].join(' '));
  }
}
