import 'package:shared_preferences/shared_preferences.dart';

import 'analytics_eligibility_policy.dart';

class DeviceAnalyticsPreferences {
  DeviceAnalyticsPreferences._();

  static const _key = 'cashsense_device_analytics_consent_v1';

  static Future<AnalyticsUserChoice> read() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getBool(_key);

    if (value == null) {
      return AnalyticsUserChoice.unset;
    }

    return value ? AnalyticsUserChoice.allowed : AnalyticsUserChoice.denied;
  }

  static Future<void> save(bool allowed) async {
    final prefs = await SharedPreferences.getInstance();

    final saved = await prefs.setBool(_key, allowed);

    if (!saved) {
      throw StateError('Unable to save device privacy preference.');
    }
  }
}
