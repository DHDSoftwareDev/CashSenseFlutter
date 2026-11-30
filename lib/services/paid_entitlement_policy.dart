/// Parses only the server's independently verified paid entitlement.
class PaidEntitlement {
  const PaidEntitlement(
    this.plan,
    this.until,
    this.environment, {
    this.trialEndsAt = 0,
  });

  final String plan;
  final int until;
  final String environment;
  final int trialEndsAt;

  bool trialActiveAt(int now) =>
      plan != 'Lifetime' && trialEndsAt > now && trialEndsAt <= until;

  static PaidEntitlement? fromProfile(
    Map<String, dynamic> profile, {
    required String accountId,
    required int now,
  }) {
    if (accountId.isEmpty || profile['userId'] != accountId) return null;
    final paid = profile['paidEntitlement'];
    if (paid is! Map || paid['storeVerified'] != true) return null;
    final platform = paid['platform'];
    final product = paid['productId'];
    final environment = paid['environment'];
    final until = paid['premiumUntil'];
    if (until is! int ||
        until <= now ||
        until > 253402300799 ||
        (environment != 'Production' && environment != 'Sandbox')) {
      return null;
    }
    const products = {
      'apple': {
        'cashsense.app.premium.monthly': 'Monthly',
        'cashsense.app.premium.annual': 'Annual',
        'cashsense.app.premium.lifetime': 'Lifetime',
      },
      'google': {
        'cashsense_premium_monthly': 'Monthly',
        'cashsense_premium_annual': 'Annual',
        'cashsense_premium_lifetime': 'Lifetime',
      },
    };
    final plan = products[platform]?[product];
    if (plan == null) return null;
    final trialEnd = paid['trialEndsAt'];
    final validTrial =
        plan != 'Lifetime' &&
        paid['isTrial'] == true &&
        trialEnd is int &&
        trialEnd > now &&
        trialEnd <= until;
    return PaidEntitlement(
      plan,
      until,
      environment as String,
      trialEndsAt: validTrial ? trialEnd : 0,
    );
  }

  bool permits({required int now, required bool sandboxAuthorized}) =>
      until > now && (environment == 'Production' || sandboxAuthorized);
}
