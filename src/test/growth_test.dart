import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hien/data/library.dart';
import 'package:hien/services/analytics.dart';
import 'package:hien/services/growth.dart';

class _FakeConsent extends Fake implements ConsentInformation {
  final update = Completer<void>();
  var updates = 0;
  var allowed = false;

  @override
  void requestConsentInfoUpdate(
    ConsentRequestParameters params,
    OnConsentInfoUpdateSuccessListener success,
    OnConsentInfoUpdateFailureListener failure,
  ) {
    updates++;
    unawaited(update.future.then((_) => success()));
  }

  @override
  Future<bool> canRequestAds() async => allowed;

  @override
  Future<PrivacyOptionsRequirementStatus> getPrivacyOptionsRequirementStatus() async => PrivacyOptionsRequirementStatus.required;
}

class _SpyAnalytics extends AnalyticsService {
  final events = <String>[];
  @override
  Future<void> init() async {}
  @override
  void logScreen(String screenName) => events.add('screen:$screenName');
  @override
  void logOnboardingCompleted() => events.add('onboarding_completed');
  @override
  void logCaptureCompleted(String mediaKind) => events.add('capture:$mediaKind');
  @override
  void logEditSaved({required String mediaKind, required String saveMode}) => events.add('edit:$mediaKind:$saveMode');
  @override
  void logExportStarted({required String mediaKind, required String destination}) => events.add('export_start:$mediaKind:$destination');
  @override
  void logExportFinished({required String mediaKind, required String destination, required String outcome}) =>
      events.add('export_finish:$mediaKind:$destination:$outcome');
  @override
  void logShareHandoff({required String mediaKind}) => events.add('share:$mediaKind');
  @override
  void logReviewEligible() => events.add('review_eligible');
  @override
  void logReviewRequestResult(String result) => events.add('review_result:$result');
  @override
  void logReviewAdGateOpened() => events.add('review_ad_gate_opened');
  @override
  void logAdConsentChecked(String status) => events.add('ad_consent:$status');
  @override
  void logAttStatus(String status) => events.add('att:$status');
  @override
  void logAdImpression({required String format, required String placement}) => events.add('ad_impression:$format:$placement');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const phoneChannel = MethodChannel('hien/phone');
  var reviewCalls = 0;

  setUp(() {
    reviewCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(phoneChannel, (call) async {
      if (call.method == 'requestReview') {
        reviewCalls++;
        return 'submitted';
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(phoneChannel, null);
  });

  test('Review-first suppresses ads until milestone is met, requests review first, and keeps ads off during same launch', () async {
    final dir = await Directory.systemTemp.createTemp('hien_growth_');
    addTearDown(() => dir.delete(recursive: true));
    final lib = Library(dir);
    final spy = _SpyAnalytics();
    final growth = GrowthCoordinator(library: lib, analytics: spy);

    // Before milestone: no review, no ads.
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 0);
    expect(growth.adsEligible, isFalse);

    // 1st task (edit): still waiting for 2nd task + local export.
    growth.recordEditSaved();
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 0);
    expect(growth.adsEligible, isFalse);

    // 2nd task (local export): triggers native In-App Review, still suppresses ads on same launch.
    growth.recordLocalExportSucceeded();
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 1);
    expect(lib.prefs.reviewRequestedAt, isNotNull);
    expect(growth.adsEligible, isFalse);
    expect(spy.events, containsAllInOrder(['review_eligible', 'review_result:submitted']));

    // Subsequent Hub visits in same launch do not request review again or open ads.
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 1);
    expect(growth.adsEligible, isFalse);
  });

  test('Review is not requested while another route is above Hub or app is paused', () async {
    final dir = await Directory.systemTemp.createTemp('hien_growth_top_');
    addTearDown(() => dir.delete(recursive: true));
    final lib = Library(dir);
    final spy = _SpyAnalytics();
    final growth = GrowthCoordinator(library: lib, analytics: spy);

    growth.recordEditSaved();
    growth.recordLocalExportSucceeded();

    // Route above Hub (e.g. Camera/Editor): must not prompt.
    growth.setHubTop(false);
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 0);

    // Back on Hub, but app paused: must not prompt.
    growth.setHubTop(true);
    growth.setResumed(false);
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 0);

    // Resumed on Hub: prompts once.
    growth.setResumed(true);
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 1);
  });

  test('Migrated user waits for a fresh task before prompting review', () async {
    final dir = await Directory.systemTemp.createTemp('hien_growth_mig_');
    addTearDown(() => dir.delete(recursive: true));
    final lib = Library(dir);
    lib.prefs.read({'prompted': 3});
    final growth = GrowthCoordinator(library: lib, analytics: _SpyAnalytics());

    // Immediately on launch without a fresh task: does not ambush user.
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 0);

    // After one fresh edit: eligible and prompts.
    growth.recordEditSaved();
    await growth.onSafeHub(welcomed: true);
    expect(reviewCalls, 1);
  });

  test('Prefs migrates legacy prompted counter safely', () {
    final p1 = Prefs()..read({'prompted': 3});
    expect(p1.reviewPrefsVersion, 1);
    expect(p1.reviewMilestoneCount, 2);
    expect(p1.hasSuccessfulLocalExport, isTrue);
    expect(p1.reviewRequestedAt, isNull);

    final p2 = Prefs()..read({'prompted': -1});
    expect(p2.reviewMilestoneCount, 1);
    expect(p2.hasSuccessfulLocalExport, isFalse);
    expect(p2.reviewRequestedAt, isNull);
  });

  group('iOS consent', () {
    const umpChannel = MethodChannel('plugins.flutter.io/google_mobile_ads/ump');
    const adsChannel = MethodChannel('plugins.flutter.io/google_mobile_ads');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late _FakeConsent consent;
    late GrowthCoordinator growth;

    setUp(() async {
      final realConsent = ConsentInformation.instance;
      ConsentInformation.instance = consent = _FakeConsent();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final dir = await Directory.systemTemp.createTemp('hien_consent_');
      final library = Library(dir);
      library.prefs.reviewRequestedAt = DateTime.now().subtract(const Duration(days: 1)).millisecondsSinceEpoch;
      growth = GrowthCoordinator(library: library, analytics: _SpyAnalytics());
      addTearDown(() async {
        growth.dispose();
        ConsentInformation.instance = realConsent;
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(umpChannel, null);
        messenger.setMockMethodCallHandler(adsChannel, null);
        await dir.delete(recursive: true);
      });
    });

    test('a safe Hub waits for the startup refresh and initializes only after ATT', () async {
      final steps = <String>[];
      final attStarted = Completer<void>();
      final attResult = Completer<String>();
      messenger.setMockMethodCallHandler(umpChannel, (call) async {
        expect(call.method, 'UserMessagingPlatform#loadAndShowConsentFormIfRequired');
        steps.add('consent form');
        return null;
      });
      messenger.setMockMethodCallHandler(phoneChannel, (call) async {
        expect(call.method, 'requestATT');
        steps.add('ATT');
        attStarted.complete();
        return attResult.future;
      });
      messenger.setMockMethodCallHandler(adsChannel, (call) async {
        if (call.method == '_init') return null;
        expect(call.method, 'MobileAds#initialize');
        steps.add('initialize');
        throw PlatformException(code: 'test_init_failure');
      });
      consent.allowed = true;
      growth.start();
      final safeHub = growth.onSafeHub(welcomed: true);
      expect(steps, isEmpty);
      consent.update.complete();
      await attStarted.future.timeout(const Duration(seconds: 2));
      await growth.onSafeHub(welcomed: true);
      expect(steps, ['consent form', 'ATT']);
      attResult.complete('denied');
      await safeHub;
      expect(consent.updates, 1);
      expect(steps, ['consent form', 'ATT', 'initialize']);
    });

    test('a native privacy form failure releases the presentation lock', () async {
      growth.start();
      consent.update.complete();
      // The UMP form channel has no native handler here, so its Future throws.
      await growth.onSafeHub(welcomed: true).timeout(const Duration(seconds: 2));
      expect(growth.presentationBusy, isFalse);
      await growth.showPrivacyOptionsForm().timeout(const Duration(seconds: 2));
      expect(growth.presentationBusy, isFalse);
      expect(growth.adsEligible, isFalse);
    });
  });
}
