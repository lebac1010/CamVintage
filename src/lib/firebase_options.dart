import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase options for RetroReel.
/// iOS values come from `ios/Runner/GoogleService-Info.plist` (project `retroreel-9d1ba`).
abstract final class DefaultFirebaseOptions {
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => ios,
      _ => null,
    };
  }

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCKryxod34VAbpKpGQJ5QYevCFrYIYI3fg',
    appId: '1:267175986416:ios:2f57cdca7784d6bbb66e35',
    messagingSenderId: '267175986416',
    projectId: 'retroreel-9d1ba',
    storageBucket: 'retroreel-9d1ba.firebasestorage.app',
    iosBundleId: 'com.cheepsoft.PerfectCam',
  );
}
