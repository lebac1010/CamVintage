import 'package:camera_android_camerax/camera_android_camerax.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// ISO, shutter time and faces: what the camera plugin leaves out. Speaks to the camera the plugin has open.
abstract final class Lens {
  static const _ch = MethodChannel('hien/lens');

  /// Faces in the viewfinder, in fractions of the picture.
  static final faces = ValueNotifier<List<Rect>>(const []);

  static Future<T?> _ask<T>(String what, Map<String, Object?> with_) async {
    try {
      return await _ch.invokeMethod<T>(what, with_);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('lens $what: ${e.message}');
      return null;
    }
  }

  /// Lowest and highest ISO, shortest and longest exposure in nanoseconds. Null when the camera only meters by itself.
  static Future<(int, int, int, int)?> range(String id) async {
    final l = await _ask<List<Object?>>('range', {'id': id});
    if (l == null || l.length != 4) return null;
    final [isoLow, isoHigh, short, long] = l.cast<int>();
    return isoHigh > isoLow && long > short ? (isoLow, isoHigh, short, long) : null;
  }

  /// Without values the camera meters by itself again.
  static Future<void> manual(String id, {int? iso, int? ns}) => _ask('manual', {'id': id, 'iso': iso, 'ns': ns});

  /// Tells Android which way up the phone is held, since the app's screen never turns. iOS sees it by itself.
  static Future<void> hold(int camera, DeviceOrientation side) async {
    if (CameraPlatform.instance is! AndroidCameraCameraX) return;
    try {
      await CameraPlatform.instance.lockCaptureOrientation(camera, side);
    } catch (e) {
      debugPrint('lens hold: $e');
    }
  }

  /// Where Android is writing the recording. When the ending goes wrong, what was filmed until then is still there.
  // ignore: invalid_use_of_visible_for_testing_member
  static String? get footage => switch (CameraPlatform.instance) { final AndroidCameraCameraX p => p.videoOutputPath, _ => null };

  static int _turn = 0;

  /// True when this phone can look for faces and now does.
  /// [wide] is a 16:9 finder; otherwise faces are measured against 4:3.
  static Future<bool> look(String id, bool on, {bool wide = false}) async {
    final turn = ++_turn;
    if (!on) {
      _ch.setMethodCallHandler(null);
      faces.value = const [];
      await _ask('faces', {'id': id, 'on': false});
      return false;
    }
    _ch.setMethodCallHandler((c) async {
      if (c.method != 'faces') return;
      final l = (c.arguments as List).cast<double>();
      faces.value = [for (var i = 0; i + 3 < l.length; i += 4) Rect.fromCenter(center: Offset(l[i], l[i + 1]), width: l[i + 2], height: l[i + 3])];
    });
    // The plugin keeps an image stream bound that nobody reads; many phones cannot carry a second one.
    if (CameraPlatform.instance case final AndroidCameraCameraX p) {
      try {
        // ignore: invalid_use_of_visible_for_testing_member
        if (p.imageAnalysis case final idle?) await p.processCameraProvider?.unbind([idle]);
      } catch (e) {
        debugPrint('lens idle: $e');
      }
    }
    if (turn != _turn) return false; // Switched off or to another lens meanwhile.
    return await _ask<bool>('faces', {'id': id, 'on': true, 'wide': wide}) ?? false;
  }
}
