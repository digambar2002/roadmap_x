import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sync/account_service.dart';

/// AdMob unit ids.
///
/// They come from dart-defines (ADMOB_BANNER_ID, ADMOB_REWARDED_ID) so real
/// ids live next to the other release settings in dart_defines.json. Without
/// them every build uses Google's public test units, which always fill and
/// never pay: clicking real ads in your own builds gets an AdMob account
/// suspended, so debug builds must stay on these.
class AdIds {
  const AdIds._();

  static const _testBanner = 'ca-app-pub-3940256099942544/9214589741';
  static const _testRewarded = 'ca-app-pub-3940256099942544/5224354917';

  static const banner = String.fromEnvironment(
    'ADMOB_BANNER_ID',
    defaultValue: _testBanner,
  );
  static const rewarded = String.fromEnvironment(
    'ADMOB_REWARDED_ID',
    defaultValue: _testRewarded,
  );

  static bool get usingTestIds => banner == _testBanner;
}

/// Ads for the free tier: one banner on a few browsing screens and an opt-in
/// rewarded video for coins. Premium accounts never load an ad.
///
/// Consent comes first. Google's UMP form is shown where the law asks for it
/// (the EEA, the UK, Switzerland and some US states); nothing is requested
/// from AdMob until [ConsentInformation.canRequestAds] says so.
class AdService {
  AdService._();
  static final AdService instance = AdService._();

  /// Coins a finished rewarded video pays, and how many a day.
  static const rewardCoins = 20;
  static const rewardsPerDay = 3;

  static const _dayKey = 'rewarded_ad_day';
  static const _countKey = 'rewarded_ad_count';

  /// True once the SDK is running and ads may be requested.
  final ready = ValueNotifier<bool>(false);

  /// Whether the "Ad privacy choices" entry must be offered in settings.
  final privacyOptionsRequired = ValueNotifier<bool>(false);

  SharedPreferences? _prefs;
  bool _started = false;
  RewardedAd? _rewarded;
  bool _loadingRewarded = false;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Ads are for free accounts only.
  static bool get showAds =>
      supported && !AccountService.instance.state.isPremium;

  Future<void> init(SharedPreferences prefs) async {
    _prefs = prefs;
    if (_started || !supported) return;
    _started = true;

    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () async {
        await ConsentForm.loadAndShowConsentFormIfRequired((_) async {
          await _startIfAllowed();
          if (!done.isCompleted) done.complete();
        });
      },
      (_) async {
        // Could not reach the consent service: use whatever was decided
        // last time (canRequestAds stays false if nothing ever was).
        await _startIfAllowed();
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future;
  }

  Future<void> _startIfAllowed() async {
    privacyOptionsRequired.value =
        await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
            PrivacyOptionsRequirementStatus.required;
    if (ready.value) return;
    if (!await ConsentInformation.instance.canRequestAds()) return;
    await MobileAds.instance.initialize();
    ready.value = true;
    if (showAds) loadRewarded();
  }

  /// Lets the user change their consent choice (required by AdMob policy
  /// wherever the consent form applies).
  Future<void> showPrivacyOptions() async {
    await ConsentForm.showPrivacyOptionsForm((_) async {
      ready.value = false;
      await _startIfAllowed();
    });
  }

  // ── Rewarded ────────────────────────────────────────────

  bool get rewardedReady => _rewarded != null;

  void loadRewarded() {
    if (!ready.value || _rewarded != null || _loadingRewarded) return;
    _loadingRewarded = true;
    RewardedAd.load(
      adUnitId: AdIds.rewarded,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _rewarded = ad;
          _loadingRewarded = false;
        },
        onAdFailedToLoad: (_) {
          _loadingRewarded = false;
          // Try again later rather than hammering a no-fill.
          Future<void>.delayed(const Duration(minutes: 1), loadRewarded);
        },
      ),
    );
  }

  /// Rewarded videos still available today.
  int get rewardsLeftToday {
    final prefs = _prefs;
    if (prefs == null) return 0;
    if (prefs.getString(_dayKey) != _today()) return rewardsPerDay;
    return (rewardsPerDay - (prefs.getInt(_countKey) ?? 0))
        .clamp(0, rewardsPerDay);
  }

  /// Plays the rewarded video. Completes with true only if the user watched
  /// it to the end, after which the day's count has been used up by one.
  Future<bool> showRewarded() async {
    final ad = _rewarded;
    if (ad == null || rewardsLeftToday <= 0) {
      loadRewarded();
      return false;
    }
    _rewarded = null;
    final result = Completer<bool>();
    var earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        loadRewarded();
        if (!result.isCompleted) result.complete(earned);
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        loadRewarded();
        if (!result.isCompleted) result.complete(false);
      },
    );
    await ad.show(onUserEarnedReward: (_, __) async {
      earned = true;
      await _countReward();
    });
    return result.future;
  }

  Future<void> _countReward() async {
    final prefs = _prefs;
    if (prefs == null) return;
    final today = _today();
    final used =
        prefs.getString(_dayKey) == today ? (prefs.getInt(_countKey) ?? 0) : 0;
    await prefs.setString(_dayKey, today);
    await prefs.setInt(_countKey, used + 1);
  }

  static String _today() {
    final n = DateTime.now();
    return '${n.year}-${n.month}-${n.day}';
  }
}
