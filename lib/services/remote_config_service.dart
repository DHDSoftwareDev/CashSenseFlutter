import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import 'remote_config_policy.dart';
import 'account_operations.dart';
import 'secure_authorization_service.dart';
import 'analytics_preferences.dart';
import 'device_analytics_preferences.dart';
import 'analytics_eligibility_policy.dart';
import 'analytics_preference_policy.dart';

class RemoteConfigService {
  RemoteConfigService._();

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static bool _initialized = false;
  static bool _fetching = false;
  static String? _fetchedAccount;
  static int? _fetchedGeneration;

  static bool get _eligible {
    final auth = SecureAuthorizationService.instance;
    return supported &&
        !AccountOperations.paused &&
        auth.userId != null &&
        auth.hasValidLease &&
        !auth.isRefreshing &&
        !auth.canUseTestingTools;
  }

  static Future<void> refresh({required bool Function() stillAllowed}) async {
    if (_fetching || !_eligible || !stillAllowed() || Firebase.apps.isEmpty) {
      return;
    }

    final auth = SecureAuthorizationService.instance;
    final account = auth.userId;
    final generation = AccountOperations.generation;

    bool current() =>
        stillAllowed() &&
        _eligible &&
        auth.userId == account &&
        AccountOperations.generation == generation;

    _fetching = true;

    try {
      final accountChoice = await AnalyticsPreferences.readChoice();
      final deviceChoice = await DeviceAnalyticsPreferences.read();

      final choice = AnalyticsPreferencePolicy.resolve(
        deviceChoice: deviceChoice,
        accountChoice: accountChoice,
        audience: AnalyticsAudience.regular,
      );

      if (!RemoteConfigPolicy.allowsFetch(
        productionApproved: RemoteConfigPolicy.productionApproved,
        privacyResolved: choice == AnalyticsUserChoice.allowed,
        sessionReady: current(),
        internalUser: auth.canUseTestingTools,
      )) {
        return;
      }

      if (_fetchedAccount == account && _fetchedGeneration == generation) {
        return;
      }

      if (!_initialized) await initialize();

      if (!_initialized || !current()) return;

      final latestAccountChoice = await AnalyticsPreferences.readChoice();
      final latestDeviceChoice = await DeviceAnalyticsPreferences.read();

      final latestChoice = AnalyticsPreferencePolicy.resolve(
        deviceChoice: latestDeviceChoice,
        accountChoice: latestAccountChoice,
        audience: AnalyticsAudience.regular,
      );

      if (!current() || latestChoice != AnalyticsUserChoice.allowed) {
        return;
      }

      await FirebaseRemoteConfig.instance.fetchAndActivate();

      if (current()) {
        _fetchedAccount = account;
        _fetchedGeneration = generation;
      }
    } catch (_) {
      debugPrint('Remote Config refresh deferred.');
    } finally {
      _fetching = false;
    }
  }

  static bool get initialized => _initialized;

  static Future<void> initialize() async {
    _initialized = false;

    if (!supported || Firebase.apps.isEmpty) {
      return;
    }

    try {
      final config = FirebaseRemoteConfig.instance;

      await config.setDefaults(RemoteConfigPolicy.defaults);

      await config.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 10),
          minimumFetchInterval: const Duration(hours: 12),
        ),
      );

      // Remote fetching is separately gated by account and consent.
      _initialized = true;
    } catch (_) {
      debugPrint('Remote Config initialization failed.');
    }
  }

  static bool getBool(String key) {
    final fallback = RemoteConfigPolicy.defaults[key];

    if (fallback is! bool) {
      return false;
    }

    // Use local defaults until production activation
    // and runtime privacy verification are approved.
    return fallback;
  }

  static String getString(String key) {
    final fallback = RemoteConfigPolicy.defaults[key];

    if (fallback is! String) {
      return '';
    }

    return RemoteConfigPolicy.sanitizeText(fallback);
  }
}
