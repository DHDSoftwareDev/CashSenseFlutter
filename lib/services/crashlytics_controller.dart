import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

class CrashlyticsController {
  CrashlyticsController._();

  static const bool productionApproved = false;

  static bool _privacyInitialized = false;

  static bool get privacyInitialized => _privacyInitialized;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static Future<void> initialize() async {
    _privacyInitialized = false;

    if (!supported || Firebase.apps.isEmpty) {
      return;
    }

    try {
      final crashlytics = FirebaseCrashlytics.instance;

      // Automatic uploads must remain disabled.
      await crashlytics.setCrashlyticsCollectionEnabled(false);

      if (crashlytics.isCrashlyticsCollectionEnabled) {
        return;
      }

      // Discard pending reports while diagnostics are inactive.
      await crashlytics.deleteUnsentReports();

      _privacyInitialized = true;
    } catch (_) {
      _privacyInitialized = false;

      debugPrint('Crash diagnostics privacy initialization failed.');
    }
  }
}
