import 'package:flutter_test/flutter_test.dart';
import 'package:cashsenseflutter/services/analytics_eligibility_policy.dart';

void main() {
  bool allowed({
    AnalyticsRegionalRule region = AnalyticsRegionalRule.defaultAllowed,
    AnalyticsUserChoice choice = AnalyticsUserChoice.unset,
    AnalyticsAudience audience = AnalyticsAudience.regular,
    bool approved = true,
    bool ready = true,
    bool resolved = true,
  }) {
    return AnalyticsEligibilityPolicy.allowsCollection(
      regionalRule: region,
      userChoice: choice,
      audience: audience,
      productionApproved: approved,
      sessionReady: ready,
      privacyResolved: resolved,
    );
  }

  test('Production disabled blocks collection', () {
    expect(allowed(approved: false), isFalse);
  });

  test('Unknown region blocks collection', () {
    expect(allowed(region: AnalyticsRegionalRule.unknown), isFalse);
  });

  test('Unknown region blocks even with local opt-in', () {
    expect(
      allowed(
        region: AnalyticsRegionalRule.unknown,
        choice: AnalyticsUserChoice.allowed,
      ),
      isFalse,
    );
  });

  test('Consent required without choice blocks collection', () {
    expect(allowed(region: AnalyticsRegionalRule.consentRequired), isFalse);
  });

  test('Required consent granted permits collection', () {
    expect(
      allowed(
        region: AnalyticsRegionalRule.consentRequired,
        choice: AnalyticsUserChoice.allowed,
      ),
      isTrue,
    );
  });

  test('Default allowed region permits collection', () {
    expect(allowed(), isTrue);
  });

  test('Opt-out overrides regional permission', () {
    expect(allowed(choice: AnalyticsUserChoice.denied), isFalse);
  });

  test('Consent withdrawal blocks collection', () {
    expect(
      allowed(
        region: AnalyticsRegionalRule.consentRequired,
        choice: AnalyticsUserChoice.denied,
      ),
      isFalse,
    );
  });

  test('Guest measurement permitted when eligible', () {
    expect(allowed(audience: AnalyticsAudience.guest), isTrue);
  });

  test('Internal users excluded', () {
    expect(allowed(audience: AnalyticsAudience.internal), isFalse);
  });

  test('Unknown audience excluded', () {
    expect(allowed(audience: AnalyticsAudience.unknown), isFalse);
  });

  test('Unresolved privacy state blocks collection', () {
    expect(allowed(resolved: false), isFalse);
  });

  test('Session transition blocks collection', () {
    expect(allowed(ready: false), isFalse);
  });
}
