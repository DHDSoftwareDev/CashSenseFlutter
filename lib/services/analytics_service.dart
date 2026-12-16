import 'dart:math';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'account_operations.dart';
import 'aws_api_service.dart';
import 'secure_authorization_service.dart';

class AnalyticsService {
  AnalyticsService._();

  static bool _enabled = false;
  static int _collectionRevision = 0;
  static String? _sessionClientId;
  static String? _identifierAccount;
  static int? _identifierGeneration;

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
    'backup_completed',
    'restore_completed',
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

    try {
      final analytics = FirebaseAnalytics.instance;

      await analytics.setAnalyticsCollectionEnabled(false);

      await analytics.setConsent(
        analyticsStorageConsentGranted: false,
        adStorageConsentGranted: false,
        adUserDataConsentGranted: false,
        adPersonalizationSignalsConsentGranted: false,
      );

      if (revision != _collectionRevision) return;

      _enabled =
          consentGranted && !internalUser && (kReleaseMode || debugTesting);
    } catch (_) {
      _enabled = false;
    }
  }

  static void resetIdentifier() {
    _sessionClientId = null;
    _identifierAccount = null;
    _identifierGeneration = null;
  }

  static String? _clientId(String account, bool Function() current) {
    if (!current()) return null;

    final generation = AccountOperations.generation;

    if (_identifierAccount != account || _identifierGeneration != generation) {
      resetIdentifier();
    }

    final random = Random.secure();

    _identifierAccount = account;
    _identifierGeneration = generation;

    return _sessionClientId ??=
        '${random.nextInt(2147483647) + 1}.${random.nextInt(2147483647) + 1}';
  }

  static Future<void> _record(String event, {String? screen}) async {
    final auth = SecureAuthorizationService.instance;
    final account = auth.userId;
    final generation = AccountOperations.generation;
    final revision = _collectionRevision;

    bool current() =>
        _enabled &&
        supported &&
        !AccountOperations.paused &&
        account != null &&
        auth.userId == account &&
        AccountOperations.generation == generation &&
        revision == _collectionRevision &&
        auth.hasValidLease &&
        !auth.isRefreshing &&
        !auth.canUseTestingTools;

    if (!current() || account == null) return;

    try {
      final clientId = _clientId(account, current);

      if (!current() || clientId == null) {
        return;
      }

      await AwsApiService.sendTelemetry(
        expectedUserId: account,
        stillAllowed: current,
        payload: {
          'kind': 'analytics',
          'consent': true,
          'platform': defaultTargetPlatform == TargetPlatform.android
              ? 'android'
              : 'ios',
          'clientId': clientId,
          'event': event,
          if (screen != null) 'screen': screen,
        },
      );
    } catch (_) {
      // Optional telemetry must never interrupt financial operations.
    }
  }

  static Future<void> screen(String name) async {
    if (!allowedScreens.contains(name)) return;
    await _record('screen_view', screen: name);
  }

  static Future<void> event(String name) async {
    if (!allowedEvents.contains(name)) return;
    await _record(name);
  }

  static Future<void> login() => _record('login');

  static Future<void> signUp() async {
    // Registration measurement is not enabled.
  }
}
