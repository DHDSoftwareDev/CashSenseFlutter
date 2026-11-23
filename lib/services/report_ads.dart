import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'database_service.dart';

class ReportAds {
  static bool get available =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static bool get eligible =>
      available && DatabaseService.subscriptionVersion.value == 'Free';

  static Future<void>? _consent;
  static DateTime? _lastFullscreen;
  static int _completedReviews = 0;
  static bool _showing = false;

  static final privacyOptionsRequired = ValueNotifier<bool>(false);

  static String _unit({
    required String android,
    required String ios,
    required String androidDemo,
    required String iosDemo,
  }) {
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final publisher = kReleaseMode ? '3193820644001678' : '3940256099942544';
    final unit = kReleaseMode
        ? (isAndroid ? android : ios)
        : (isAndroid ? androidDemo : iosDemo);
    return 'ca-app-pub-$publisher/$unit';
  }

  static Future<bool> canRequest() async {
    if (!eligible) return false;
    if (!kReleaseMode) return true;

    await (_consent ??= _updateConsent());
    return eligible && await ConsentInformation.instance.canRequestAds();
  }

  static Future<void> _updateConsent() async {
    final completed = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired((_) {
        completed.complete();
      }),
      (_) => completed.complete(),
    );
    await completed.future;
    privacyOptionsRequired.value =
        await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
  }

  static void showPrivacyOptions() {
    ConsentForm.showPrivacyOptionsForm((_) {});
  }

  static bool get _interstitialCooldownElapsed {
    final last = _lastFullscreen;
    return last == null ||
        DateTime.now().difference(last) >= const Duration(minutes: 10);
  }

  static bool get shouldPreloadInterstitial =>
      eligible && !_showing && _interstitialCooldownElapsed &&
      _completedReviews >= 2;

  static void recordCompletedReview() {
    if (eligible && _completedReviews < 3) _completedReviews++;
  }

  static Future<InterstitialAd?> loadInterstitial() async {
    if (!shouldPreloadInterstitial || !await canRequest()) return null;
    final result = Completer<InterstitialAd?>();
    await InterstitialAd.load(
      adUnitId: _unit(
        android: '1329635673',
        ios: '3834003377',
        androidDemo: '1033173712',
        iosDemo: '4411468910',
      ),
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: result.complete,
        onAdFailedToLoad: (_) => result.complete(null),
      ),
    );
    return result.future;
  }

  static Future<void> showInterstitial(InterstitialAd ad) async {
    if (!eligible || _showing || !_interstitialCooldownElapsed ||
        _completedReviews < 3) {
      await ad.dispose();
      return;
    }

    _showing = true;
    void release(InterstitialAd ad) {
      _showing = false;
      unawaited(ad.dispose());
    }

    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdShowedFullScreenContent: (_) {
        _lastFullscreen = DateTime.now();
        _completedReviews = 0;
      },
      onAdDismissedFullScreenContent: release,
      onAdFailedToShowFullScreenContent: (ad, _) => release(ad),
    );
    try {
      await ad.show();
    } catch (_) {
      release(ad);
    }
  }

  static Future<bool> watchRewarded({
    required bool Function() placementIsCurrent,
  }) async {
    if (_showing || !await canRequest() || !placementIsCurrent()) return false;

    final loaded = Completer<RewardedAd?>();
    await RewardedAd.load(
      adUnitId: _unit(
        android: '3955799015',
        ios: '1739544263',
        androidDemo: '5224354917',
        iosDemo: '1712485313',
      ),
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: loaded.complete,
        onAdFailedToLoad: (_) => loaded.complete(null),
      ),
    );
    final ad = await loaded.future;
    if (ad == null) return false;
    if (!eligible || _showing || !placementIsCurrent()) {
      await ad.dispose();
      return false;
    }

    final completion = Completer<bool>();
    var earned = false;
    _showing = true;
    void finish(bool reward) {
      if (completion.isCompleted) return;
      _showing = false;
      unawaited(ad.dispose());
      completion.complete(reward);
    }

    ad.fullScreenContentCallback = FullScreenContentCallback<RewardedAd>(
      onAdShowedFullScreenContent: (_) => _lastFullscreen = DateTime.now(),
      onAdDismissedFullScreenContent: (_) => finish(earned),
      onAdFailedToShowFullScreenContent: (_, _) => finish(false),
    );
    try {
      await ad.show(onUserEarnedReward: (_, _) => earned = true);
    } catch (_) {
      finish(false);
    }
    return completion.future;
  }
}
