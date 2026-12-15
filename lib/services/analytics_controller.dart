import 'dart:async';

import 'account_operations.dart';
import 'analytics_preferences.dart';
import 'analytics_service.dart';
import 'secure_authorization_service.dart';

class AnalyticsController {
  AnalyticsController._();

  static final _authorization = SecureAuthorizationService.instance;

  static bool _started = false;
  static bool _suspended = true;
  static int _revision = 0;

  // Do not enable until privacy and runtime tests pass.
  static const bool _productionApproved = false;

  static Future<void> _pending = Future<void>.value();

  static Future<void> initialize() async {
    if (!_started) {
      _started = true;
      _authorization.addListener(_authorizationChanged);
    }

    await refresh();
  }

  static void _authorizationChanged() {
    unawaited(refresh());
  }

  static bool get _eligible =>
      _started &&
      _productionApproved &&
      !_suspended &&
      !AccountOperations.paused &&
      _authorization.userId != null &&
      _authorization.hasValidLease &&
      !_authorization.canUseTestingTools;

  static Future<void> refresh() {
    final revision = ++_revision;
    final account = _authorization.userId;
    final generation = AccountOperations.generation;

    if (!_eligible) {
      AnalyticsService.blockEvents();
    }

    _pending = _pending.then((_) async {
      try {
        final consent = await AnalyticsPreferences.isEnabled();

        final enable =
            revision == _revision &&
            account == _authorization.userId &&
            generation == AccountOperations.generation &&
            consent &&
            _eligible;

        await AnalyticsService.setCollectionEnabled(
          enable,
          internalUser: !enable,
        );

        if (revision != _revision ||
            account != _authorization.userId ||
            generation != AccountOperations.generation ||
            !_eligible) {
          await AnalyticsService.setCollectionEnabled(
            false,
            internalUser: true,
          );
        }
      } catch (_) {
        AnalyticsService.blockEvents();

        await AnalyticsService.setCollectionEnabled(false, internalUser: true);
      }
    });

    return _pending;
  }

  static Future<void> suspend() {
    _suspended = true;
    AnalyticsService.blockEvents();
    return refresh();
  }

  static Future<void> resume() {
    _suspended = false;
    return refresh();
  }

  static Future<void> updatePreference(bool value) async {
    if (!value) {
      AnalyticsService.blockEvents();
    }

    try {
      await AnalyticsPreferences.setEnabled(value);
    } finally {
      unawaited(refresh());
    }
  }
}
