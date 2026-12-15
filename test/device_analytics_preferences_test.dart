import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cashsenseflutter/services/device_analytics_preferences.dart';
import 'package:cashsenseflutter/services/analytics_eligibility_policy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('New device has no Analytics choice', () async {
    expect(await DeviceAnalyticsPreferences.read(), AnalyticsUserChoice.unset);
  });

  test('Explicit permission is saved', () async {
    await DeviceAnalyticsPreferences.save(true);

    expect(
      await DeviceAnalyticsPreferences.read(),
      AnalyticsUserChoice.allowed,
    );
  });

  test('Explicit denial is saved', () async {
    await DeviceAnalyticsPreferences.save(false);

    expect(await DeviceAnalyticsPreferences.read(), AnalyticsUserChoice.denied);
  });

  test('Permission can be withdrawn', () async {
    await DeviceAnalyticsPreferences.save(true);
    await DeviceAnalyticsPreferences.save(false);

    expect(await DeviceAnalyticsPreferences.read(), AnalyticsUserChoice.denied);
  });

  test('Permission can be granted after denial', () async {
    await DeviceAnalyticsPreferences.save(false);
    await DeviceAnalyticsPreferences.save(true);

    expect(
      await DeviceAnalyticsPreferences.read(),
      AnalyticsUserChoice.allowed,
    );
  });

  test('Device preference does not overwrite account preference', () async {
    const accountKey = 'cashsense_usage_analytics_consent_v2_test';

    SharedPreferences.setMockInitialValues({accountKey: true});

    await DeviceAnalyticsPreferences.save(false);

    final prefs = await SharedPreferences.getInstance();

    expect(prefs.getBool(accountKey), isTrue);

    expect(await DeviceAnalyticsPreferences.read(), AnalyticsUserChoice.denied);
  });
}
