import 'secure_authorization_service.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'database_service.dart';

class ReportAds {
  static bool get available =>
      !kReleaseMode &&
      SecureAuthorizationService.instance.canUseTestingTools &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static bool get eligible => available && DatabaseService.adsAllowed;

  static Future<void>? _consent;
  static DateTime? _lastFullscreen;
  static int _completedReviews = 0;
  static bool _showing = false;

  static final privacyOptionsRequired = ValueNotifier<bool>(false);

  static String _unit({required String androidDemo, required String iosDemo}) {
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    const publisher = '3940256099942544';
    final unit = isAndroid ? androidDemo : iosDemo;
    return 'ca-app-pub-$publisher/$unit';
  }

  static Future<bool> canRequest() async {
    if (!eligible) return false;
    if (!kReleaseMode) return true;

    await (_consent ??= _updateConsent());
    return eligible && await ConsentInformation.instance.canRequestAds();
  }

  static Future<bool> canRequestBanner() async {
    if (!DatabaseService.adsAllowed || kIsWeb) return false;
    if (!kReleaseMode) return true;
    try {
      await (_consent ??= _updateConsent()).timeout(
        const Duration(seconds: 20),
      );
      return DatabaseService.adsAllowed &&
          await ConsentInformation.instance.canRequestAds();
    } catch (_) {
      return false;
    }
  }

  static Future<void> _updateConsent() async {
    final completed = Completer<void>();
    void finish() {
      if (!completed.isCompleted) completed.complete();
    }

    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired((_) {
        finish();
      }),
      (_) => finish(),
    );
    await completed.future;
    privacyOptionsRequired.value =
        await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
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
      eligible &&
      !_showing &&
      _interstitialCooldownElapsed &&
      _completedReviews >= 2;

  static void recordCompletedReview() {
    if (eligible && _completedReviews < 3) _completedReviews++;
  }

  static Future<InterstitialAd?> loadInterstitial() async {
    if (!shouldPreloadInterstitial || !await canRequest()) return null;
    final result = Completer<InterstitialAd?>();
    await InterstitialAd.load(
      adUnitId: _unit(androidDemo: '1033173712', iosDemo: '4411468910'),
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: result.complete,
        onAdFailedToLoad: (_) => result.complete(null),
      ),
    );
    return result.future;
  }

  static Future<void> showInterstitial(InterstitialAd ad) async {
    if (kReleaseMode ||
        !eligible ||
        _showing ||
        !_interstitialCooldownElapsed ||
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
      adUnitId: _unit(androidDemo: '5224354917', iosDemo: '1712485313'),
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
