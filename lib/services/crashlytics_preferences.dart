import 'package:shared_preferences/shared_preferences.dart';

class CrashlyticsPreferences {
  CrashlyticsPreferences._();

  static const _key = 'cashsense_device_crash_diagnostics_consent_v1';

  static Future<bool> isAllowed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_key) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> save(bool allowed) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setBool(_key, allowed);

    if (!saved) {
      throw StateError('Unable to save crash diagnostics preference.');
    }
  }
}
