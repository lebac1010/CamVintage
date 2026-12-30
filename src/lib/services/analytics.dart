import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Privacy-safe product & funnel analytics.
/// Uses a no-op implementation in tests and degrades safely when offline or unconfigured.
abstract class AnalyticsService {
  const AnalyticsService();

  static const AnalyticsService noop = _NoopAnalyticsService();

  Future<void> init();
  void logScreen(String screenName);
  void logOnboardingCompleted();
  void logCaptureCompleted(String mediaKind);
  void logEditSaved({required String mediaKind, required String saveMode});
  void logExportStarted({required String mediaKind, required String destination});
  void logExportFinished({required String mediaKind, required String destination, required String outcome});
  void logShareHandoff({required String mediaKind});
  void logReviewEligible();
  void logReviewRequestResult(String result);
  void logReviewAdGateOpened();
  void logAdConsentChecked(String status);
  void logAttStatus(String status);
  void logAdImpression({required String format, required String placement});
}

class _NoopAnalyticsService extends AnalyticsService {
  const _NoopAnalyticsService();
  @override
  Future<void> init() async {}
  @override
  void logScreen(String screenName) {}
  @override
  void logOnboardingCompleted() {}
  @override
  void logCaptureCompleted(String mediaKind) {}
  @override
  void logEditSaved({required String mediaKind, required String saveMode}) {}
  @override
  void logExportStarted({required String mediaKind, required String destination}) {}
  @override
  void logExportFinished({required String mediaKind, required String destination, required String outcome}) {}
  @override
  void logShareHandoff({required String mediaKind}) {}
  @override
  void logReviewEligible() {}
  @override
  void logReviewRequestResult(String result) {}
  @override
  void logReviewAdGateOpened() {}
  @override
  void logAdConsentChecked(String status) {}
  @override
  void logAttStatus(String status) {}
  @override
  void logAdImpression({required String format, required String placement}) {}
}

class FirebaseAnalyticsService extends AnalyticsService {
  FirebaseAnalytics? _analytics;
  bool _ready = false;
  String? _lastScreen;
  String? _pendingScreen;

  @override
  Future<void> init() async {
    if (_ready) return;
    final options = DefaultFirebaseOptions.currentPlatform;
    if (options == null) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
      _analytics = FirebaseAnalytics.instance;
      await _analytics!.setAnalyticsCollectionEnabled(true);
      _ready = true;
      final pending = _pendingScreen;
      _pendingScreen = null;
      if (pending != null) {
        _lastScreen = null;
        logScreen(pending);
      }
    } catch (e) {
      debugPrint('analytics init: $e');
    }
  }

  void _send(String name, [Map<String, Object>? params]) {
    final a = _analytics;
    if (!_ready || a == null) return;
    unawaited(a.logEvent(name: name, parameters: params).catchError((Object e) {
      debugPrint('analytics $name: $e');
    }));
  }

  @override
  void logScreen(String screenName) {
    if (screenName.isEmpty || screenName == _lastScreen) return;
    if (!_ready || _analytics == null) {
      _pendingScreen = screenName;
      return;
    }
    _lastScreen = screenName;
    unawaited(_analytics!.logScreenView(screenName: screenName).catchError((Object e) {
      debugPrint('analytics screen $screenName: $e');
    }));
  }

  @override
  void logOnboardingCompleted() => _send('onboarding_completed');

  @override
  void logCaptureCompleted(String mediaKind) => _send('capture_completed', {'media_kind': mediaKind});

  @override
  void logEditSaved({required String mediaKind, required String saveMode}) =>
      _send('edit_saved', {'media_kind': mediaKind, 'save_mode': saveMode});

  @override
  void logExportStarted({required String mediaKind, required String destination}) =>
      _send('export_started', {'media_kind': mediaKind, 'destination': destination});

  @override
  void logExportFinished({required String mediaKind, required String destination, required String outcome}) =>
      _send('export_finished', {'media_kind': mediaKind, 'destination': destination, 'outcome': outcome});

  @override
  void logShareHandoff({required String mediaKind}) => _send('share_handoff', {'media_kind': mediaKind});

  @override
  void logReviewEligible() => _send('review_eligible');

  @override
  void logReviewRequestResult(String result) => _send('review_request_result', {'result': result});

  @override
  void logReviewAdGateOpened() => _send('review_ad_gate_opened');

  @override
  void logAdConsentChecked(String status) => _send('ad_consent_checked', {'status': status});

  @override
  void logAttStatus(String status) => _send('att_status', {'status': status});

  @override
  void logAdImpression({required String format, required String placement}) =>
      _send('ad_impression', {'format': format, 'placement': placement});
}
