import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../services/database_service.dart';
import '../services/report_ads.dart';

const adTestingEnabled =
    kDebugMode && bool.fromEnvironment('CASHSENSE_AD_TESTING');

const useAndroidAdMobTestUnits =
    kDebugMode &&
    adTestingEnabled &&
    bool.fromEnvironment('CASHSENSE_ANDROID_ADMOB_UNITS');

const useIosAdMobTestUnits =
    kDebugMode &&
    adTestingEnabled &&
    bool.fromEnvironment('CASHSENSE_IOS_ADMOB_UNITS');

String? get _bannerAdUnitId => switch (defaultTargetPlatform) {
  TargetPlatform.android =>
    kReleaseMode
        ? 'ca-app-pub-3193820644001678/1636980832'
        : 'ca-app-pub-3940256099942544/9214589741',
  TargetPlatform.iOS =>
    kReleaseMode
        ? 'ca-app-pub-3193820644001678/9448428184'
        : 'ca-app-pub-3940256099942544/2435281174',
  _ => null,
};

class BannerAdWidget extends StatelessWidget {
  const BannerAdWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final adUnitId = kIsWeb ? null : _bannerAdUnitId;
    if (adUnitId == null ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        ModalRoute.isCurrentOf(context) == false) {
      return const SizedBox.shrink();
    }

    return ValueListenableBuilder<bool>(
      valueListenable: DatabaseService.adEligibility,
      builder: (context, allowed, child) {
        if (!allowed || !DatabaseService.adsAllowed) {
          return const SizedBox.shrink();
        }

        final safePadding = MediaQuery.paddingOf(context);
        final orientation = MediaQuery.orientationOf(context);
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - safePadding.horizontal - 32)
                .floor();
            if (width <= 0) return const SizedBox.shrink();

            return _AdaptiveBanner(
              key: ValueKey((adUnitId, width, orientation)),
              adUnitId: adUnitId,
              width: width,
            );
          },
        );
      },
    );
  }
}

class _AdaptiveBanner extends StatefulWidget {
  const _AdaptiveBanner({
    required super.key,
    required this.adUnitId,
    required this.width,
  });

  final String adUnitId;
  final int width;

  @override
  State<_AdaptiveBanner> createState() => _AdaptiveBannerState();
}

class _AdaptiveBannerState extends State<_AdaptiveBanner> {
  BannerAd? _ad;
  AdSize? _size;
  bool _loaded = false;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      if (!await ReportAds.canRequestBanner()) {
        if (mounted && DatabaseService.adsAllowed) {
          _handleFailure('Ad consent not confirmed');
        }
        return;
      }
      if (!mounted || !DatabaseService.adsAllowed) return;
      final size =
          _size ??
          await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
            widget.width,
          );
      if (!mounted || !DatabaseService.adsAllowed) {
        return;
      }
      if (size == null) {
        _handleFailure('No adaptive banner size available');
        return;
      }

      final banner = BannerAd(
        adUnitId: widget.adUnitId,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (!mounted ||
                !identical(_ad, ad) ||
                !DatabaseService.adsAllowed) {
              return;
            }
            _log('loaded');
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, error) {
            if (!mounted || !identical(_ad, ad)) return;
            _handleFailure('${error.domain}/${error.code}: ${error.message}');
          },
          onAdImpression: (ad) {
            if (mounted && identical(_ad, ad)) _log('impression');
          },
        ),
      );
      setState(() {
        _size = size;
        _ad = banner;
      });
      await banner.load();
    } catch (error) {
      if (mounted) _handleFailure('Load error: $error');
    }
  }

  void _handleFailure(String message) {
    _log(message);
    final failedAd = _ad;
    setState(() {
      _ad = null;
      _loaded = false;
    });
    if (failedAd != null) _disposeAfterFrame(failedAd);

    _retry?.cancel();
    _retry = Timer(const Duration(minutes: 1), () => unawaited(_load()));
  }

  void _log(String message) {
    if (kDebugMode || adTestingEnabled) {
      debugPrint('CashSense banner ${widget.adUnitId}: $message');
    }
  }

  void _disposeAfterFrame(BannerAd ad) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ad.dispose());
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    final ad = _ad;
    _ad = null;
    if (ad != null) unawaited(ad.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = _size;
    if (size == null) return const SizedBox.shrink();

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Center(
        heightFactor: 1,
        child: SizedBox(
          width: size.width.toDouble(),
          height: size.height.toDouble(),
          child: _loaded ? AdWidget(ad: _ad!) : null,
        ),
      ),
    );
  }
}
