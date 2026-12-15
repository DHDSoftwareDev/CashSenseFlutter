import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import 'remote_config_policy.dart';

class RemoteConfigService {
  RemoteConfigService._();

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static bool _initialized = false;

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

      // No remote fetch or activation during this phase.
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
