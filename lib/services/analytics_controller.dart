import 'dart:async';

import 'account_operations.dart';
import 'analytics_preferences.dart';
import 'analytics_preference_policy.dart';
import 'device_analytics_preferences.dart';
import 'analytics_eligibility_policy.dart';
import 'analytics_service.dart';
import 'remote_config_service.dart';
import 'secure_authorization_service.dart';

class AnalyticsController {
  AnalyticsController._();

  static final _authorization = SecureAuthorizationService.instance;

  static bool _started = false;
  static bool _suspended = true;
  static int _revision = 0;
  static int _privacyWrites = 0;
  static bool _privacyWriteFailed = false;
  static Future<void> _privacyQueue = Future<void>.value();
  static Timer? _eligibilityMonitor;
  static bool _lastEligibility = false;

  // Enables consent-gated AWS telemetry, not native collection.
  static const bool _productionApproved = true;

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

  // Worldwide explicit opt-in policy.
  // Analytics requires affirmative permission regardless of region.
  static const _regionalRule = AnalyticsRegionalRule.consentRequired;

  static bool get _eligible =>
      _started &&
      _productionApproved &&
      !_suspended &&
      _privacyWrites == 0 &&
      !_privacyWriteFailed &&
      !AccountOperations.paused &&
      _authorization.userId != null &&
      _authorization.hasValidLease &&
      !_authorization.isRefreshing &&
      !_authorization.canUseTestingTools;

  static bool get telemetrySessionEligible => _eligible;

  static int get privacyRevision => _revision;

  static Future<void> refresh() {
    _lastEligibility = _eligible;
    final revision = ++_revision;
    final account = _authorization.userId;
    final generation = AccountOperations.generation;

    AnalyticsService.blockEvents();

    _pending = _pending.then((_) async {
      if (revision != _revision) return;
      try {
        final accountChoice = await AnalyticsPreferences.readChoice();

        final deviceChoice = await DeviceAnalyticsPreferences.read();

        final audience = _authorization.canUseTestingTools
            ? AnalyticsAudience.internal
            : _authorization.userId == null || !_authorization.hasValidLease
            ? AnalyticsAudience.unknown
            : AnalyticsAudience.regular;

        final choice = AnalyticsPreferencePolicy.resolve(
          deviceChoice: deviceChoice,
          accountChoice: accountChoice,
          audience: audience,
        );

        final enable =
            revision == _revision &&
            account == _authorization.userId &&
            generation == AccountOperations.generation &&
            _eligible &&
            AnalyticsEligibilityPolicy.allowsCollection(
              regionalRule: _regionalRule,
              userChoice: choice,
              audience: audience,
              productionApproved: _productionApproved,
              sessionReady: _eligible,
              privacyResolved: choice == AnalyticsUserChoice.allowed,
            );

        if (revision != _revision) return;

        await AnalyticsService.setCollectionEnabled(
          enable,
          internalUser: !enable,
        );

        if (enable &&
            AnalyticsService.enabled &&
            revision == _revision &&
            _eligible) {
          unawaited(
            RemoteConfigService.refresh(
              stillAllowed: () =>
                  revision == _revision &&
                  _eligible &&
                  AnalyticsService.enabled,
            ),
          );
        }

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
    AnalyticsService.resetIdentifier();
    _suspended = true;
    AnalyticsService.blockEvents();
    return refresh();
  }

  static Future<void> resume() {
    _suspended = false;
    return refresh();
  }

  static Future<void> _writePrivacyPreference(Future<void> Function() save) {
    _privacyWrites++;
    AnalyticsService.resetIdentifier();
    AnalyticsService.blockEvents();

    final disable = refresh();

    final operation = _privacyQueue.then((_) async {
      try {
        await disable;

        await AnalyticsService.setCollectionEnabled(false, internalUser: true);

        await save();
      } catch (_) {
        _privacyWriteFailed = true;
        rethrow;
      } finally {
        _privacyWrites--;
        await refresh();
      }
    });

    _privacyQueue = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return operation;
  }

  static Future<void> updateDevicePreference(bool value) {
    return _writePrivacyPreference(
      () => DeviceAnalyticsPreferences.save(value),
    );
  }

  static Future<void> updatePreference(bool value) {
    final account = _authorization.userId;
    final generation = AccountOperations.generation;

    return _writePrivacyPreference(() async {
      if (account == null ||
          account != _authorization.userId ||
          generation != AccountOperations.generation ||
          AccountOperations.paused) {
        throw StateError('Account session changed.');
      }

      await AnalyticsPreferences.setEnabled(value);
    });
  }
}
