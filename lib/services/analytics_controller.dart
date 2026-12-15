import 'dart:async';

import 'account_operations.dart';
import 'analytics_preferences.dart';
import 'analytics_eligibility_policy.dart';
import 'analytics_service.dart';
import 'secure_authorization_service.dart';

class AnalyticsController {
  AnalyticsController._();

  static final _authorization = SecureAuthorizationService.instance;

  static bool _started = false;
  static bool _suspended = true;
  static int _revision = 0;
  static Timer? _eligibilityMonitor;
  static bool _lastEligibility = false;

  // Do not enable until privacy and runtime tests pass.
  static const bool _productionApproved = false;

  static Future<void> _pending = Future<void>.value();

  static Future<void> initialize() async {
    if (!_started) {
      _started = true;
      _authorization.addListener(_authorizationChanged);

      if (_productionApproved) {
        _eligibilityMonitor ??= Timer.periodic(const Duration(seconds: 1), (_) {
          final eligible = _eligible;

          if (eligible != _lastEligibility) {
            _lastEligibility = eligible;
            unawaited(refresh());
          }
        });
      }
    }

    await refresh();
  }

  static void _authorizationChanged() {
    unawaited(refresh());
  }

  // Unknown until a reliable regional policy source
  // has been implemented and verified.
  static const _regionalRule = AnalyticsRegionalRule.unknown;

  static bool get _eligible =>
      _started &&
      _productionApproved &&
      !_suspended &&
      !AccountOperations.paused &&
      _authorization.userId != null &&
      _authorization.hasValidLease &&
      !_authorization.isRefreshing &&
      !_authorization.canUseTestingTools;

  static Future<void> refresh() {
    _lastEligibility = _eligible;
    final revision = ++_revision;
    final account = _authorization.userId;
    final generation = AccountOperations.generation;

    AnalyticsService.blockEvents();

    _pending = _pending.then((_) async {
      try {
        final consent = await AnalyticsPreferences.isEnabled();

        final enable =
            revision == _revision &&
            account == _authorization.userId &&
            generation == AccountOperations.generation &&
            _eligible &&
            AnalyticsEligibilityPolicy.allowsCollection(
              regionalRule: _regionalRule,
              userChoice: consent
                  ? AnalyticsUserChoice.allowed
                  : AnalyticsUserChoice.denied,
              audience: _authorization.canUseTestingTools
                  ? AnalyticsAudience.internal
                  : AnalyticsAudience.regular,
              productionApproved: _productionApproved,
              sessionReady: _eligible,
              privacyResolved: consent,
            );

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
