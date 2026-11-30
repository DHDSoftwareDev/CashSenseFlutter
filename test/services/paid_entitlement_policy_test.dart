import 'package:flutter_test/flutter_test.dart';
import 'package:cashsenseflutter/services/paid_entitlement_policy.dart';

void main() {
  const now = 1700000000;
  Map<String, dynamic> profile({
    String platform = 'apple',
    String product = 'cashsense.app.premium.monthly',
    String environment = 'Production',
    Object until = now + 100,
    bool verified = true,
    String user = 'account-a',
  }) => {
    'userId': user,
    'paidEntitlement': <String, dynamic>{
      'storeVerified': verified,
      'platform': platform,
      'productId': product,
      'environment': environment,
      'premiumUntil': until,
    },
  };
  PaidEntitlement? parse(Map<String, dynamic> p) =>
      PaidEntitlement.fromProfile(p, accountId: 'account-a', now: now);
  test(
    'verified Apple monthly',
    () => expect(parse(profile())?.plan, 'Monthly'),
  );
  test(
    'verified Google annual',
    () => expect(
      parse(
        profile(platform: 'google', product: 'cashsense_premium_annual'),
      )?.plan,
      'Annual',
    ),
  );
  test(
    'verified lifetime',
    () => expect(
      parse(
        profile(product: 'cashsense.app.premium.lifetime', until: 253402300799),
      )?.plan,
      'Lifetime',
    ),
  );
  test(
    'legacy Premium profile rejected',
    () => expect(
      parse({
        'userId': 'account-a',
        'isPremium': true,
        'premiumSource': 'apple',
      }),
      isNull,
    ),
  );
  test(
    'unverified payment rejected',
    () => expect(parse(profile(verified: false)), isNull),
  );
  test(
    'wrong user rejected',
    () => expect(parse(profile(user: 'account-b')), isNull),
  );
  test(
    'expired payment rejected',
    () => expect(parse(profile(until: now)), isNull),
  );
  test(
    'malformed expiry rejected',
    () => expect(parse(profile(until: '1700000100')), isNull),
  );
  test(
    'unknown environment rejected',
    () => expect(parse(profile(environment: 'Other')), isNull),
  );
  test(
    'cross-store product rejected',
    () => expect(parse(profile(platform: 'google')), isNull),
  );
  test('sandbox requires authorization', () {
    final paid = parse(profile(environment: 'Sandbox'))!;
    expect(paid.permits(now: now, sandboxAuthorized: false), isFalse);
    expect(paid.permits(now: now, sandboxAuthorized: true), isTrue);
  });
  test(
    'production survives tester revocation',
    () => expect(
      parse(profile())!.permits(now: now, sandboxAuthorized: false),
      isTrue,
    ),
  );
  test(
    'expiry removes paid access',
    () => expect(
      parse(profile())!.permits(now: now + 100, sandboxAuthorized: true),
      isFalse,
    ),
  );
  test(
    'developer does not hide paid subscription',
    () => expect(
      parse({
        ...profile(),
        'developerAuthorized': true,
        'premiumSource': 'dev',
      })?.plan,
      'Monthly',
    ),
  );
  test('verified trial metadata is bounded by store expiry', () {
    final p = profile();
    final paid = p['paidEntitlement'] as Map<String, dynamic>;
    paid.addAll({'isTrial': true, 'trialEndsAt': now + 50});
    final entitlement = parse(p)!;
    expect(entitlement.trialActiveAt(now), isTrue);
    expect(entitlement.trialActiveAt(now + 50), isFalse);
    paid['trialEndsAt'] = now + 101;
    expect(parse(p)!.trialActiveAt(now), isFalse);
    paid['trialEndsAt'] = 'invalid';
    expect(parse(p)!.trialActiveAt(now), isFalse);
    paid.addAll({'isTrial': false, 'trialEndsAt': now + 50});
    expect(parse(p)!.trialActiveAt(now), isFalse);
  });
  test('lifetime ignores trial metadata', () {
    final p = profile(product: 'cashsense.app.premium.lifetime');
    (p['paidEntitlement'] as Map<String, dynamic>).addAll({
      'isTrial': true,
      'trialEndsAt': now + 50,
    });
    expect(parse(p)!.trialActiveAt(now), isFalse);
  });
}
