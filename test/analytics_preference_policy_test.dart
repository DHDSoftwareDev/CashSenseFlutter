import 'package:flutter_test/flutter_test.dart';

import 'package:cashsenseflutter/services/analytics_eligibility_policy.dart';
import 'package:cashsenseflutter/services/analytics_preference_policy.dart';

void main() {
  const allowed = AnalyticsUserChoice.allowed;
  const denied = AnalyticsUserChoice.denied;
  const unset = AnalyticsUserChoice.unset;

  AnalyticsUserChoice resolve(
    AnalyticsUserChoice device,
    AnalyticsUserChoice account, {
    AnalyticsAudience audience = AnalyticsAudience.regular,
  }) {
    return AnalyticsPreferencePolicy.resolve(
      deviceChoice: device,
      accountChoice: account,
      audience: audience,
    );
  }

  test('Device denial overrides account permission', () {
    expect(resolve(denied, allowed), denied);
  });

  test('Account denial overrides device permission', () {
    expect(resolve(allowed, denied), denied);
  });

  test('Both permissions allow eligibility', () {
    expect(resolve(allowed, allowed), allowed);
  });

  test('Existing account permission is preserved', () {
    expect(resolve(unset, allowed), allowed);
  });

  test('Device permission does not grant account consent', () {
    expect(resolve(allowed, unset), unset);
  });

  test('Unset preferences remain unset', () {
    expect(resolve(unset, unset), unset);
  });

  test('Device denial blocks guest eligibility', () {
    expect(resolve(denied, unset, audience: AnalyticsAudience.guest), denied);
  });

  test('Guest permission uses device choice', () {
    expect(resolve(allowed, unset, audience: AnalyticsAudience.guest), allowed);
  });

  test('Guest without permission remains unset', () {
    expect(resolve(unset, allowed, audience: AnalyticsAudience.guest), unset);
  });

  test('Internal users remain excluded', () {
    expect(
      resolve(allowed, allowed, audience: AnalyticsAudience.internal),
      denied,
    );
  });

  test('Unknown audience remains excluded', () {
    expect(
      resolve(allowed, allowed, audience: AnalyticsAudience.unknown),
      denied,
    );
  });

  test('Device withdrawal overrides previous permission', () {
    expect(resolve(allowed, allowed), allowed);
    expect(resolve(denied, allowed), denied);
  });
}
