import 'package:shared_preferences/shared_preferences.dart';
import 'account_storage.dart';
import 'analytics_eligibility_policy.dart';
import 'account_operations.dart';
import 'secure_authorization_service.dart';

class AnalyticsPreferences {
  AnalyticsPreferences._();

  static const String _consentPrefix = 'cashsense_usage_analytics_consent_v2';

  static String? _keyFor(String? subject) {
    if (subject == null || subject.isEmpty) {
      return null;
    }

    return '${_consentPrefix}_${AccountStorage.keyFor(subject)}';
  }

  static Future<bool> isEnabled() async {
    return await readChoice() == AnalyticsUserChoice.allowed;
  }

  static Future<AnalyticsUserChoice> readChoice() async {
    try {
      final authorization = SecureAuthorizationService.instance;
      final subject = authorization.userId;
      final generation = AccountOperations.generation;
      final key = _keyFor(subject);

      if (key == null) return AnalyticsUserChoice.denied;

      final prefs = await SharedPreferences.getInstance();

      if (authorization.userId != subject ||
          AccountOperations.generation != generation) {
        return AnalyticsUserChoice.denied;
      }

      final value = prefs.getBool(key);

      if (value == null) {
        return AnalyticsUserChoice.unset;
      }

      return value ? AnalyticsUserChoice.allowed : AnalyticsUserChoice.denied;
    } catch (_) {
      return AnalyticsUserChoice.denied;
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    final authorization = SecureAuthorizationService.instance;
    final subject = authorization.userId;
    final generation = AccountOperations.generation;
    final key = _keyFor(subject);

    if (key == null || AccountOperations.paused) {
      throw StateError(
        'An active account is required to change Analytics preferences.',
      );
    }

    final prefs = await SharedPreferences.getInstance();

    if (authorization.userId != subject ||
        AccountOperations.generation != generation ||
        AccountOperations.paused) {
      throw StateError('Account session changed.');
    }

    final saved = await prefs.setBool(key, enabled);

    if (!saved) {
      throw StateError('Unable to save Analytics preference.');
    }
  }
}
