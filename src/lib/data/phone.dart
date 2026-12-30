import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A social app on this phone.
class Network {
  const Network(this.name, this.package, this.icon);
  final String name, package;

  /// The app's own icon as PNG; null when it is not installed.
  final Uint8List? icon;
}

/// The few things only the phone itself can answer. Nothing here talks to the internet.
abstract final class Phone {
  static const _ch = MethodChannel('hien/phone');

  static const known = {
    'com.instagram.android': 'Instagram', 'com.facebook.katana': 'Facebook', 'com.instagram.barcelona': 'Threads',
    'com.zhiliaoapp.musically': 'TikTok', 'com.ss.android.ugc.trill': 'TikTok', 'com.twitter.android': 'X', 'com.zing.zalo': 'Zalo',
    'com.facebook.orca': 'Messenger', 'com.whatsapp': 'WhatsApp', 'org.telegram.messenger': 'Telegram', 'com.pinterest': 'Pinterest',
    'com.snapchat.android': 'Snapchat', 'com.google.android.youtube': 'YouTube',
  };

  /// The installed networks that take [mime], in the order above. Empty on iOS, which only has its own share sheet.
  static Future<List<Network>> networks(String mime, {bool many = false}) async {
    try {
      final got = await _ch.invokeMapMethod<String, Uint8List>('networks', {'of': known.keys.toList(), 'mime': mime, 'many': many}) ?? const {};
      return [for (final e in known.entries) if (got[e.key] case final i?) Network(e.value, e.key, i)];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Opens [package] with the files already attached. False when that app does not take them.
  static Future<bool> send(String package, List<String> files, String mime, String text) async {
    try {
      return await _ch.invokeMethod<bool>('send', {'to': package, 'files': files, 'mime': mime, 'text': text}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('send: $e');
      return false;
    }
  }

  static int _jobs = 0;

  /// Runs [job] with the app kept at work. Jobs inside jobs share one notice: Android lets nobody start a new one from behind.
  static Future<T> during<T>(String title, Future<T> Function() job) async {
    if (_jobs++ == 0) await work(title);
    try {
      return await job();
    } finally {
      if (--_jobs == 0) await rest();
    }
  }

  /// Keeps the app at work, with a notice, when the person leaves it. Call again with [done] in percent, then [rest].
  static Future<void> work(String title, [int? done]) async {
    try {
      await _ch.invokeMethod('work', {'title': title, 'done': done});
    } catch (_) {} // Then it only works while open.
  }

  static Future<void> rest() async {
    try {
      await _ch.invokeMethod('rest');
    } catch (_) {}
  }

  /// Completes once the app is on screen. Other apps cannot be opened from behind.
  static Future<void> front() async {
    while (const [AppLifecycleState.paused, AppLifecycleState.hidden].contains(WidgetsBinding.instance.lifecycleState)) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
  }

  /// When the picture or video at [path] was taken, if the file says so and says something believable.
  static Future<DateTime?> taken(String path) async {
    try {
      final ms = await _ch.invokeMethod<int>('taken', {'path': path});
      if (ms == null) return null;
      final d = DateTime.fromMillisecondsSinceEpoch(ms), now = DateTime.now();
      return d.year < 1980 || d.isAfter(now.add(const Duration(days: 1))) ? null : d;
    } catch (_) {
      return null;
    }
  }

  /// The phone's own page of permissions for this app.
  static Future<void> settings() async {
    try {
      await _ch.invokeMethod('settings');
    } catch (_) {}
  }

  static Future<String?> version() async {
    try {
      return await _ch.invokeMethod<String>('version');
    } catch (_) {
      return null;
    }
  }

  /// The small card of the system, or with [page] the place in the store where opinions are written.
  static Future<bool> store({bool page = false}) async {
    try {
      return await _ch.invokeMethod<bool>('store', {'page': page}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Requests the native In-App Review prompt. Returns `submitted`, `unavailable`, or `error`.
  static Future<String> requestReview() async {
    try {
      return await _ch.invokeMethod<String>('requestReview') ?? 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    } catch (_) {
      return 'error';
    }
  }

  /// Requests iOS App Tracking Transparency authorization.
  /// Returns `authorized`, `denied`, `restricted`, `notDetermined`, `unsupported`, or `error`.
  static Future<String> requestATT() async {
    try {
      return await _ch.invokeMethod<String>('requestATT') ?? 'unsupported';
    } on MissingPluginException {
      return 'unsupported';
    } catch (_) {
      return 'error';
    }
  }

  /// Opens a letter to [to] in the mail app. False where there is none.
  static Future<bool> mail(String to, String subject, String body) async {
    try {
      return await _ch.invokeMethod<bool>('mail', {'to': to, 'subject': subject, 'body': body}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Asks for the permission to know the place. False when it was refused, now or earlier.
  static Future<bool> mayLocate() async {
    try {
      await _ch.invokeListMethod<double>('where');
      return true;
    } on PlatformException catch (e) {
      return e.code != 'denied';
    } on MissingPluginException {
      return true;
    }
  }

  static Future<(double, double)?> where() async {
    try {
      final l = await _ch.invokeListMethod<double>('where');
      return l == null ? null : (l[0], l[1]);
    } catch (_) {
      return null;
    }
  }
}
