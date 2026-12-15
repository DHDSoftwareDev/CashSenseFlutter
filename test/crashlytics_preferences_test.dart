import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cashsenseflutter/services/crashlytics_preferences.dart';
import 'package:cashsenseflutter/services/crashlytics_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Crash diagnostics default to denied', () async {
    expect(await CrashlyticsPreferences.isAllowed(), isFalse);
  });

  test('Explicit diagnostic preference can be saved', () async {
    await CrashlyticsPreferences.save(true);
    expect(await CrashlyticsPreferences.isAllowed(), isTrue);
  });

  test('Diagnostic permission can be withdrawn', () async {
    await CrashlyticsPreferences.save(true);
    await CrashlyticsPreferences.save(false);
    expect(await CrashlyticsPreferences.isAllowed(), isFalse);
  });

  test('Diagnostic permission can be granted again', () async {
    await CrashlyticsPreferences.save(false);
    await CrashlyticsPreferences.save(true);
    expect(await CrashlyticsPreferences.isAllowed(), isTrue);
  });

  test('Analytics permission does not grant diagnostics', () async {
    SharedPreferences.setMockInitialValues({
      'cashsense_device_analytics_consent_v1': true,
    });

    expect(await CrashlyticsPreferences.isAllowed(), isFalse);
  });

  test('Diagnostic preference does not change Analytics', () async {
    SharedPreferences.setMockInitialValues({
      'cashsense_device_analytics_consent_v1': false,
    });

    await CrashlyticsPreferences.save(true);

    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getBool('cashsense_device_analytics_consent_v1'), isFalse);
  });

  test('Production diagnostics remain disabled', () {
    expect(CrashlyticsController.productionApproved, isFalse);
  });
}
