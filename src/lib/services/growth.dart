import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../data/library.dart';
import '../data/phone.dart';
import 'analytics.dart';

/// AdMob unit IDs.
/// Debug builds default to Google's official test ad units unless `--dart-define=USE_PROD_ADS=true`.
abstract final class AdUnits {
  static const _useProdInDebug = bool.fromEnvironment('USE_PROD_ADS', defaultValue: false);
  static bool get _useTest => kDebugMode && !_useProdInDebug;

  static const _iosProdBanner = String.fromEnvironment(
    'ADMOB_IOS_BANNER',
    defaultValue: 'ca-app-pub-3140297845585854/2821219270',
  );
  static const _iosProdInterstitial = String.fromEnvironment(
    'ADMOB_IOS_INTERSTITIAL',
    defaultValue: 'ca-app-pub-3140297845585854/5856721352',
  );

  static const _iosTestBanner = 'ca-app-pub-3940256099942544/2934735716';
  static const _iosTestInterstitial = 'ca-app-pub-3940256099942544/4411468910';

  static String? get shelfBanner {
    if (Platform.isIOS) return _useTest ? _iosTestBanner : _iosProdBanner;
    return null;
  }

  static String? get browseInterstitial {
    if (Platform.isIOS) return _useTest ? _iosTestInterstitial : _iosProdInterstitial;
    return null;
  }
}

/// Coordinates In-App Review (strictly prioritized first), UMP Consent, iOS ATT, and AdMob Ads.
///
/// Priority state machine:
/// 1. Waiting for review: ads, ATT, and automatic UMP forms are suppressed until the user completes
///    at least 2 creative tasks (including >= 1 successful local save/export and at least 1 fresh
///    task in this launch for migrated users) and native In-App Review has been requested.
/// 2. Review cooldown: after review handoff, ads stay suppressed for the rest of that launch
///    AND for at least [reviewCooldown] (default 10 minutes).
/// 3. Consent & ATT: on a later cold launch after cooldown, UMP form is shown on a safe foreground
///    Hub screen if required; then iOS ATT is requested once before `MobileAds.initialize()`.
/// 4. Ads eligible: Shelf inline banner and rate-limited browse interstitial become eligible only
///    while Hub is the top route and app is resumed.
class GrowthCoordinator extends ChangeNotifier {
  GrowthCoordinator({
    required Library library,
    required AnalyticsService analytics,
    bool enabled = true,
  })  : _library = library,
        _analytics = analytics,
        _enabled = enabled,
        _launchAt = DateTime.now();

  factory GrowthCoordinator.noop(Library library) =>
      GrowthCoordinator(library: library, analytics: AnalyticsService.noop, enabled: false);

  static const _cooldownMinutes = int.fromEnvironment('REVIEW_AD_COOLDOWN_MIN', defaultValue: 10);
  static const Duration reviewCooldown = Duration(minutes: _cooldownMinutes);
  static const Duration reviewRetryCooldown = Duration(hours: 24);
  static const Duration bannerReloadCooldown = Duration(minutes: 2);
  static const Duration interstitialLaunchDelay = Duration(minutes: 10);

  final Library _library;
  final AnalyticsService _analytics;
  final bool _enabled;
  final DateTime _launchAt;

  bool _adsInitialized = false;
  bool _adsEligible = false;
  bool _privacyOptionsRequired = false;
  bool _presentationBusy = false;
  bool _isHubTop = true;
  bool _isResumed = true;
  bool _didFreshTaskThisLaunch = false;
  bool _requestedReviewThisLaunch = false;
  bool _loggedReviewEligibleThisLaunch = false;
  bool _loggedAdGateOpenedThisLaunch = false;
  bool _interstitialShownThisLaunch = false;
  bool _consentFlowDoneThisLaunch = false;
  bool _consentInFlight = false;
  bool _attCheckedThisLaunch = false;
  int _generation = 0;

  DateTime? _lastBannerLoadAt;
  InterstitialAd? _interstitial;
  bool _loadingInterstitial = false;

  bool get enabled => _enabled;
  bool get isHubTop => _isHubTop;
  bool get isResumed => _isResumed;
  int get generation => _generation;
  bool get adsEligible => _enabled && _adsEligible && !_presentationBusy && !_requestedReviewThisLaunch;
  bool get canShowShelfBanner => adsEligible && _isHubTop && _isResumed;
  bool get privacyOptionsRequired => _enabled && _privacyOptionsRequired;
  bool get presentationBusy => _presentationBusy;

  bool get _hasSupportedAdPlatform => Platform.isIOS;

  bool get _isReviewRequested => _library.prefs.reviewRequestedAt != null;

  bool get _isReviewMilestoneMet {
    final p = _library.prefs;
    return _didFreshTaskThisLaunch && p.reviewMilestoneCount >= 2 && p.hasSuccessfulLocalExport;
  }

  bool get _canRetryReviewAttempt {
    final last = _library.prefs.reviewLastAttemptAt;
    if (last == null) return true;
    return DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(last)) >= reviewRetryCooldown;
  }

  bool get _isAdGateOpen {
    if (!_enabled || !_hasSupportedAdPlatform) return false;
    if (_requestedReviewThisLaunch) return false;
    final reqAt = _library.prefs.reviewRequestedAt;
    if (reqAt == null) return false;
    return DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(reqAt)) >= reviewCooldown;
  }

  bool canLoadShelfBanner({required bool hasLoadedAd, required bool sameWidth}) {
    if (!canShowShelfBanner) return false;
    if (hasLoadedAd && sameWidth) return false;
    final last = _lastBannerLoadAt;
    if (last != null && DateTime.now().difference(last) < bannerReloadCooldown) return false;
    return true;
  }

  void markShelfBannerLoadAttempt() {
    _lastBannerLoadAt = DateTime.now();
  }

  /// Tracks whether Hub is currently the top route (no Camera/Editor/FilmPage/Sheet above it).
  void setHubTop(bool value) {
    if (_isHubTop == value) return;
    _isHubTop = value;
    notifyListeners();
  }

  /// Tracks foreground resumed state.
  void setResumed(bool value) {
    if (_isResumed == value) return;
    _isResumed = value;
    notifyListeners();
  }

  /// Refreshes UMP consent status silently in the background on startup without showing any UI.
  void start() {
    if (!_enabled || !_hasSupportedAdPlatform) return;
    _refreshConsentInfo(allowPresentForm: false);
  }

  /// Call when an edit is committed/saved.
  void recordEditSaved() {
    if (!_enabled) return;
    _didFreshTaskThisLaunch = true;
    final p = _library.prefs;
    if (p.reviewMilestoneCount < 2) {
      p.reviewMilestoneCount++;
      _library.save().ignore();
    }
  }

  /// Call when a photo or video is successfully saved to the local Photos/Gallery.
  void recordLocalExportSucceeded() {
    if (!_enabled) return;
    _didFreshTaskThisLaunch = true;
    final p = _library.prefs;
    var changed = false;
    if (!p.hasSuccessfulLocalExport) {
      p.hasSuccessfulLocalExport = true;
      changed = true;
    }
    if (p.reviewMilestoneCount < 2) {
      p.reviewMilestoneCount++;
      changed = true;
    }
    if (changed) _library.save().ignore();
  }

  /// Call when the user is on a safe foreground Hub screen (not Welcome, Camera, Editor, Export, Share).
  Future<void> onSafeHub({required bool welcomed}) async {
    if (!_enabled || !welcomed || !_isHubTop || !_isResumed || _presentationBusy) return;

    // Priority 1: In-App Review strictly before any UMP form, ATT prompt, or Ad.
    if (!_isReviewRequested) {
      if (_isReviewMilestoneMet && _canRetryReviewAttempt) {
        await _requestInAppReview();
      }
      return;
    }

    // Priority 2: Wait for a later cold launch + cooldown after review handoff.
    if (!_isAdGateOpen) return;

    if (!_loggedAdGateOpenedThisLaunch) {
      _loggedAdGateOpenedThisLaunch = true;
      _analytics.logReviewAdGateOpened();
    }

    // Priority 3: UMP consent form (if required) -> iOS ATT -> MobileAds init -> Ads eligible.
    if (!_consentFlowDoneThisLaunch && !_consentInFlight) {
      _refreshConsentInfo(allowPresentForm: true);
    } else if (_consentFlowDoneThisLaunch && !_adsEligible) {
      await _evaluateAdEligibility();
    }
  }

  Future<void> _requestInAppReview() async {
    if (_presentationBusy || _isReviewRequested || !_isHubTop || !_isResumed) return;
    if (!_loggedReviewEligibleThisLaunch) {
      _loggedReviewEligibleThisLaunch = true;
      _analytics.logReviewEligible();
    }
    _presentationBusy = true;
    _requestedReviewThisLaunch = true;
    notifyListeners();

    try {
      final p = _library.prefs;
      p.reviewLastAttemptAt = DateTime.now().millisecondsSinceEpoch;
      await _library.save();

      if (!_isHubTop || !_isResumed) return;
      final result = await Phone.requestReview();
      _analytics.logReviewRequestResult(result);
      if (result == 'submitted') {
        p.reviewRequestedAt = DateTime.now().millisecondsSinceEpoch;
        await _library.save();
      }
    } catch (e) {
      debugPrint('requestReview: $e');
      _analytics.logReviewRequestResult('error');
    } finally {
      _presentationBusy = false;
      notifyListeners();
    }
  }

  void _refreshConsentInfo({required bool allowPresentForm}) {
    if (_consentInFlight || !_hasSupportedAdPlatform) return;
    _consentInFlight = true;
    final gen = _generation;
    final params = ConsentRequestParameters();
    ConsentInformation.instance.requestConsentInfoUpdate(
      params,
      () async {
        _consentInFlight = false;
        if (gen != _generation) return;
        await _syncPrivacyOptionsStatus();
        if (allowPresentForm && _isAdGateOpen && _isHubTop && _isResumed && !_presentationBusy) {
          await _presentConsentFormIfRequired();
        }
      },
      (FormError error) async {
        _consentInFlight = false;
        if (gen != _generation) return;
        debugPrint('UMP update error: ${error.errorCode} ${error.message}');
        await _syncPrivacyOptionsStatus();
        if (allowPresentForm && _isAdGateOpen && _isHubTop && _isResumed) {
          await _evaluateAdEligibility();
        }
      },
    );
  }

  Future<void> _presentConsentFormIfRequired() async {
    if (_presentationBusy || _consentFlowDoneThisLaunch || !_isHubTop || !_isResumed) return;
    _presentationBusy = true;
    notifyListeners();
    try {
      final done = Completer<void>();
      ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
        if (error != null) {
          debugPrint('UMP form error: ${error.errorCode} ${error.message}');
        }
        if (!done.isCompleted) done.complete();
      });
      await done.future;
      _consentFlowDoneThisLaunch = true;
    } finally {
      _presentationBusy = false;
      notifyListeners();
    }
    await _syncPrivacyOptionsStatus();
    await _evaluateAdEligibility();
  }

  Future<void> _syncPrivacyOptionsStatus() async {
    try {
      final status = await ConsentInformation.instance.getPrivacyOptionsRequirementStatus();
      final req = status == PrivacyOptionsRequirementStatus.required;
      if (req != _privacyOptionsRequired) {
        _privacyOptionsRequired = req;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _requestAttIfNeeded() async {
    if (!Platform.isIOS || _attCheckedThisLaunch || !_isHubTop || !_isResumed || _presentationBusy) return;
    _attCheckedThisLaunch = true;
    _presentationBusy = true;
    notifyListeners();
    try {
      final status = await Phone.requestATT();
      _analytics.logAttStatus(status);
    } catch (e) {
      debugPrint('requestATT: $e');
    } finally {
      _presentationBusy = false;
      notifyListeners();
    }
  }

  Future<void> _evaluateAdEligibility() async {
    final gen = _generation;
    if (!_isAdGateOpen) {
      if (_adsEligible) {
        _adsEligible = false;
        _disposeInterstitial();
        notifyListeners();
      }
      return;
    }
    try {
      final canRequest = await ConsentInformation.instance.canRequestAds();
      if (gen != _generation) return;
      _analytics.logAdConsentChecked(canRequest ? 'allowed' : 'blocked');
      if (!canRequest) {
        if (_adsEligible) {
          _adsEligible = false;
          _disposeInterstitial();
          notifyListeners();
        }
        return;
      }

      // Request iOS ATT after UMP settles and strictly before initializing MobileAds.
      if (Platform.isIOS && !_attCheckedThisLaunch) {
        if (!_isHubTop || !_isResumed) return;
        await _requestAttIfNeeded();
        if (gen != _generation) return;
      }

      if (!_adsInitialized) {
        await MobileAds.instance.initialize();
        if (gen != _generation) return;
        _adsInitialized = true;
      }
      if (!_adsEligible) {
        _adsEligible = true;
        notifyListeners();
      }
      _preloadInterstitial();
    } catch (e) {
      debugPrint('ad eligibility: $e');
      _analytics.logAdConsentChecked('error');
    }
  }

  /// User-initiated privacy options entry point from Settings.
  Future<void> showPrivacyOptionsForm() async {
    if (!_enabled || !_hasSupportedAdPlatform || _presentationBusy) return;
    _generation++;
    _adsEligible = false;
    _disposeInterstitial();
    _presentationBusy = true;
    notifyListeners();
    try {
      final done = Completer<void>();
      ConsentForm.showPrivacyOptionsForm((FormError? error) {
        if (error != null) {
          debugPrint('UMP privacy options error: ${error.errorCode} ${error.message}');
        }
        if (!done.isCompleted) done.complete();
      });
      await done.future;
    } finally {
      _presentationBusy = false;
      notifyListeners();
    }
    await _syncPrivacyOptionsStatus();
    await _evaluateAdEligibility();
  }

  void _preloadInterstitial() {
    if (!adsEligible || _interstitialShownThisLaunch || _loadingInterstitial || _interstitial != null) return;
    final unitId = AdUnits.browseInterstitial;
    if (unitId == null) return;
    final gen = _generation;
    _loadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingInterstitial = false;
          if (gen != _generation || !adsEligible) {
            ad.dispose();
            return;
          }
          _interstitial = ad;
        },
        onAdFailedToLoad: (error) {
          _loadingInterstitial = false;
          debugPrint('interstitial load failed: ${error.code} ${error.message}');
        },
      ),
    );
  }

  /// Shows an already-loaded interstitial on a safe browsing transition (max 1 per launch, >= 10 min after launch).
  /// Never blocks navigation or waits for a network load.
  void maybeShowBrowseInterstitial() {
    if (!adsEligible || !_isHubTop || !_isResumed || _interstitialShownThisLaunch) return;
    if (DateTime.now().difference(_launchAt) < interstitialLaunchDelay) return;
    final ad = _interstitial;
    if (ad == null) {
      _preloadInterstitial();
      return;
    }
    _interstitial = null;
    _interstitialShownThisLaunch = true;
    _presentationBusy = true;
    notifyListeners();

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdImpression: (_) => _analytics.logAdImpression(format: 'interstitial', placement: 'shelf_browse'),
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _presentationBusy = false;
        notifyListeners();
      },
      onAdFailedToShowFullScreenContent: (a, err) {
        debugPrint('interstitial show failed: ${err.code} ${err.message}');
        a.dispose();
        _presentationBusy = false;
        notifyListeners();
      },
    );
    ad.show();
  }

  void _disposeInterstitial() {
    _interstitial?.dispose();
    _interstitial = null;
  }

  @override
  void dispose() {
    _disposeInterstitial();
    super.dispose();
  }
}
