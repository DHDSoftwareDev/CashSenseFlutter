import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'account_operations.dart';
import 'secure_authorization_service.dart';

class AnalyticsService {
  AnalyticsService._();

  static bool _enabled = false;
  static int _collectionRevision = 0;

  static bool get enabled => _enabled;

  static void blockEvents() {
    _collectionRevision++;
    _enabled = false;
  }

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static const allowedScreens = <String>{
    'dashboard',
    'transactions',
    'categories',
    'reports',
    'accounts',
    'payees',
    'settings',
    'login',
    'signup',
    'premium',
  };

  static const allowedEvents = <String>{
    'account_created',
    'transaction_added',
    'bill_added',
    'premium_screen_viewed',
    'trial_started',
    'premium_activated',
    'backup_completed',
    'restore_completed',
    'device_sync_completed',
    'theme_changed',
  };

  static Future<void> setCollectionEnabled(
    bool consentGranted, {
    required bool internalUser,
    bool debugTesting = false,
  }) async {
    final revision = ++_collectionRevision;
    _enabled = false;

    if (!supported || Firebase.apps.isEmpty) return;

    final shouldEnable =
        consentGranted && !internalUser && (kReleaseMode || debugTesting);

    try {
      final analytics = FirebaseAnalytics.instance;

      if (!shouldEnable) {
        await analytics.setAnalyticsCollectionEnabled(false);
      }

      await analytics.setConsent(
        analyticsStorageConsentGranted: shouldEnable,
        adStorageConsentGranted: false,
        adUserDataConsentGranted: false,
        adPersonalizationSignalsConsentGranted: false,
      );

      if (shouldEnable) {
        if (revision != _collectionRevision) {
          await analytics.setAnalyticsCollectionEnabled(false);
          await analytics.setConsent(analyticsStorageConsentGranted: false);
          return;
        }

        await analytics.setAnalyticsCollectionEnabled(true);

        if (revision != _collectionRevision) {
          await analytics.setAnalyticsCollectionEnabled(false);
          await analytics.setConsent(analyticsStorageConsentGranted: false);
          return;
        }

        _enabled = true;
      }
    } catch (_) {
      _enabled = false;

      try {
        await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);
      } catch (_) {}

      debugPrint('Analytics consent configuration unavailable');
    }
  }

  static Future<void> _record(
    Future<void> Function(FirebaseAnalytics analytics) action,
  ) async {
    final authorization = SecureAuthorizationService.instance;

    if (!_enabled ||
        !supported ||
        Firebase.apps.isEmpty ||
        AccountOperations.paused ||
        authorization.userId == null ||
        !authorization.hasValidLease ||
        authorization.isRefreshing ||
        authorization.canUseTestingTools) {
      return;
    }

    try {
      await action(FirebaseAnalytics.instance);
    } catch (_) {
      debugPrint('Analytics event unavailable');
    }
  }

  static Future<void> screen(String name) async {
    if (!allowedScreens.contains(name)) return;

    await _record((analytics) => analytics.logScreenView(screenName: name));
  }

  static Future<void> event(String name) async {
    if (!allowedEvents.contains(name)) return;

    await _record((analytics) => analytics.logEvent(name: name));
  }

  static Future<void> login() async {
    await _record((analytics) => analytics.logLogin(loginMethod: 'email'));
  }

  static Future<void> signUp() async {
    await _record((analytics) => analytics.logSignUp(signUpMethod: 'email'));
  }
}
