import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../services/database_service.dart';
import '../services/secure_authorization_service.dart';
import '../services/report_ads.dart';

bool get supportsAdTesting =>
    DatabaseService.testAdsAllowed &&
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

String _testUnit(String android, String ios) {
  if (!supportsAdTesting) {
    throw StateError('Ad diagnostics are not authorized.');
  }
  final unit = defaultTargetPlatform == TargetPlatform.android ? android : ios;
  return 'ca-app-pub-3940256099942544/$unit';
}

enum _TestFormat { interstitial, rewarded, appOpen }

class AdTestingScreen extends StatefulWidget {
  const AdTestingScreen({super.key});

  @override
  State<AdTestingScreen> createState() => _AdTestingScreenState();
}

class _AdTestingScreenState extends State<AdTestingScreen>
    with WidgetsBindingObserver {
  final _plan = DatabaseService.localMembershipVersion;
  AdWithoutView? _readyAd;
  Timer? _appOpenTimeout;
  bool _loading = false;
  bool _showing = false;
  bool _backgrounded = false;
  bool _rewardEarned = false;
  int _request = 0;
  String _status = 'Choose a format to load a Google test ad.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _plan.addListener(_planChanged);
    DatabaseService.simulationVersion.addListener(_planChanged);
    SecureAuthorizationService.instance.addListener(_planChanged);
  }

  void _planChanged() {
    if (!supportsAdTesting || _plan.value != 'Free') {
      _request++;
      _clearReadyAd();
      _loading = false;
      _rewardEarned = false;
    }
    setState(() {});
  }

  void _clearReadyAd() {
    _appOpenTimeout?.cancel();
    final ad = _readyAd;
    _readyAd = null;
    _backgrounded = false;
    if (ad != null) unawaited(ad.dispose());
  }

  Future<void> _load(_TestFormat format) async {
    if (!supportsAdTesting ||
        _plan.value != 'Free' ||
        _loading ||
        _showing ||
        _readyAd != null) {
      return;
    }
    final request = ++_request;
    setState(() {
      _loading = true;
      _status = 'Requesting a test ad…';
      if (format == _TestFormat.rewarded) _rewardEarned = false;
    });

    void failed(Object error) {
      if (!mounted || request != _request || !_loading) return;
      setState(() {
        _loading = false;
        _status = 'Load failed: $error';
      });
    }

    void loaded(AdWithoutView ad) {
      if (!mounted ||
          request != _request ||
          !supportsAdTesting ||
          _plan.value != 'Free') {
        unawaited(ad.dispose());
        return;
      }
      setState(() {
        _loading = false;
        _readyAd = ad;
        _status = ad is AppOpenAd
            ? 'App-open ad ready. Leave CashSense and return within 2 minutes.'
            : 'Test ad ready to show.';
      });
      if (ad is AppOpenAd) {
        _appOpenTimeout = Timer(const Duration(minutes: 2), () {
          _clearReadyAd();
          setState(() => _status = 'App-open test expired. Load it again.');
        });
      }
    }

    try {
      if (!await ReportAds.canRequest()) {
        failed('Ad consent not confirmed.');
        return;
      }

      if (!mounted || request != _request || !supportsAdTesting) return;

      switch (format) {
        case _TestFormat.interstitial:
          await InterstitialAd.load(
            adUnitId: _testUnit('1033173712', '4411468910'),
            request: const AdRequest(),
            adLoadCallback: InterstitialAdLoadCallback(
              onAdLoaded: loaded,
              onAdFailedToLoad: failed,
            ),
          );
        case _TestFormat.rewarded:
          await RewardedAd.load(
            adUnitId: _testUnit('5224354917', '1712485313'),
            request: const AdRequest(),
            rewardedAdLoadCallback: RewardedAdLoadCallback(
              onAdLoaded: loaded,
              onAdFailedToLoad: failed,
            ),
          );
        case _TestFormat.appOpen:
          await AppOpenAd.load(
            adUnitId: _testUnit('9257395921', '5575463023'),
            request: const AdRequest(),
            adLoadCallback: AppOpenAdLoadCallback(
              onAdLoaded: loaded,
              onAdFailedToLoad: failed,
            ),
          );
      }
    } catch (error) {
      failed(error);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_readyAd is! AppOpenAd) return;
    if (state == AppLifecycleState.paused) _backgrounded = true;
    if (state == AppLifecycleState.resumed && _backgrounded) {
      unawaited(_showReadyAd());
    }
  }

  Future<void> _showReadyAd() async {
    final ad = _readyAd;
    if (ad == null ||
        _showing ||
        !supportsAdTesting ||
        _plan.value != 'Free' ||
        ModalRoute.isCurrentOf(context) != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }

    _appOpenTimeout?.cancel();
    setState(() {
      _readyAd = null;
      _backgrounded = false;
      _showing = true;
      _status = 'Opening test ad…';
    });

    var finished = false;
    var recordedImpression = false;
    void finish(String message) {
      if (finished) return;
      finished = true;
      unawaited(ad.dispose());
      if (mounted) {
        setState(() {
          _showing = false;
          _status = message;
        });
      }
    }

    FullScreenContentCallback<T> callbacks<T extends AdWithoutView>() {
      return FullScreenContentCallback<T>(
        onAdImpression: (_) {
          recordedImpression = true;
          if (mounted) setState(() => _status = 'Impression recorded.');
        },
        onAdDismissedFullScreenContent: (_) => finish(
          recordedImpression
              ? 'Test ad closed. Impression recorded.'
              : 'Test ad closed before an impression was recorded.',
        ),
        onAdFailedToShowFullScreenContent: (_, error) =>
            finish('Show failed: $error'),
      );
    }

    try {
      switch (ad) {
        case InterstitialAd interstitial:
          interstitial.fullScreenContentCallback = callbacks<InterstitialAd>();
          await interstitial.show();
        case RewardedAd rewarded:
          rewarded.fullScreenContentCallback = callbacks<RewardedAd>();
          await rewarded.show(
            onUserEarnedReward: (_, _) {
              if (mounted && supportsAdTesting && _plan.value == 'Free') {
                setState(() => _rewardEarned = true);
              }
            },
          );
        case AppOpenAd appOpen:
          appOpen.fullScreenContentCallback = callbacks<AppOpenAd>();
          await appOpen.show();
        default:
          finish('Unsupported test format.');
      }
    } catch (error) {
      finish('Show failed: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _plan.removeListener(_planChanged);
    DatabaseService.simulationVersion.removeListener(_planChanged);
    SecureAuthorizationService.instance.removeListener(_planChanged);
    _clearReadyAd();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final free = supportsAdTesting && _plan.value == 'Free';
    final canLoad = free && !_loading && !_showing && _readyAd == null;
    return Scaffold(
      appBar: AppBar(title: const Text('Ad testing')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(free ? _status : 'Ads are disabled for this plan.'),
          if (!free)
            const Text(
              'Select Free Mode in Membership Testing to run these tests.',
            ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: canLoad
                ? () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const _NativeAdTestScreen(),
                    ),
                  )
                : null,
            child: const Text('Test native ad'),
          ),
          OutlinedButton(
            onPressed: canLoad ? () => _load(_TestFormat.interstitial) : null,
            child: const Text('Load interstitial'),
          ),
          OutlinedButton(
            onPressed: canLoad ? () => _load(_TestFormat.rewarded) : null,
            child: const Text('Load rewarded ad for a sample report'),
          ),
          OutlinedButton(
            onPressed: canLoad ? () => _load(_TestFormat.appOpen) : null,
            child: const Text('Arm app-open ad for next resume'),
          ),
          if (free && _readyAd != null) ...[
            if (_readyAd is! AppOpenAd)
              FilledButton(
                onPressed: _showReadyAd,
                child: Text(
                  _readyAd is RewardedAd
                      ? 'Watch ad for sample report'
                      : 'Show test interstitial',
                ),
              ),
            TextButton(
              onPressed: () => setState(() {
                _clearReadyAd();
                _status = 'Test canceled.';
              }),
              child: const Text('Cancel test'),
            ),
          ],
          if (free && _rewardEarned)
            const Card(
              child: ListTile(
                title: Text('Sample report unlocked'),
                subtitle: Text('Example spending · Groceries: \$45'),
              ),
            ),
        ],
      ),
    );
  }
}

class _NativeAdTestScreen extends StatelessWidget {
  const _NativeAdTestScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Native ad test')),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          DatabaseService.localMembershipVersion,
          DatabaseService.simulationVersion,
          SecureAuthorizationService.instance,
        ]),
        builder: (context, child) =>
            supportsAdTesting &&
                DatabaseService.localMembershipVersion.value == 'Free'
            ? const _NativeAdPreview()
            : const Center(child: Text('Ads are disabled for this plan.')),
      ),
    );
  }
}

class _NativeAdPreview extends StatefulWidget {
  const _NativeAdPreview();

  @override
  State<_NativeAdPreview> createState() => _NativeAdPreviewState();
}

class _NativeAdPreviewState extends State<_NativeAdPreview> {
  NativeAd? _ad;
  bool _loaded = false;
  String _status = 'Requesting a native test ad…';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!supportsAdTesting || DatabaseService.simulatedLocalPremium) return;

    if (!await ReportAds.canRequest()) {
      if (mounted) {
        setState(() => _status = 'Ad consent not confirmed.');
      }
      return;
    }

    if (!mounted || !supportsAdTesting) return;

    final ad = NativeAd(
      adUnitId: _testUnit('2247696110', '3986624511'),
      request: const AdRequest(),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.small,
      ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (!mounted || !identical(_ad, ad) || !supportsAdTesting) return;
          setState(() {
            _loaded = true;
            _status = 'Native test ad loaded.';
          });
        },
        onAdImpression: (ad) {
          if (!mounted || !identical(_ad, ad) || !supportsAdTesting) return;
          setState(() => _status = 'Native impression recorded.');
        },
        onAdFailedToLoad: (ad, error) => _failed(ad, error),
      ),
    );
    _ad = ad;
    try {
      await ad.load();
    } catch (error) {
      _failed(ad, error);
    }
  }

  void _failed(Ad ad, Object error) {
    if (!mounted || !identical(_ad, ad)) return;
    setState(() {
      _ad = null;
      _loaded = false;
      _status = 'Native load failed: $error';
    });
    unawaited(ad.dispose());
  }

  @override
  void dispose() {
    final ad = _ad;
    _ad = null;
    if (ad != null) unawaited(ad.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(_status),
        if (_loaded && supportsAdTesting)
          SizedBox(height: 120, child: AdWidget(ad: _ad!)),
      ],
    );
  }
}
