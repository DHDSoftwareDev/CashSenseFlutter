enum AnalyticsRegionalRule { unknown, consentRequired, defaultAllowed }

enum AnalyticsUserChoice { unset, allowed, denied }

enum AnalyticsAudience { unknown, guest, regular, internal }

class AnalyticsEligibilityPolicy {
  AnalyticsEligibilityPolicy._();

  static bool allowsCollection({
    required AnalyticsRegionalRule regionalRule,
    required AnalyticsUserChoice userChoice,
    required AnalyticsAudience audience,
    required bool productionApproved,
    required bool sessionReady,
    required bool privacyResolved,
  }) {
    if (!productionApproved || !sessionReady || !privacyResolved) {
      return false;
    }

    if (audience == AnalyticsAudience.unknown ||
        audience == AnalyticsAudience.internal) {
      return false;
    }

    if (userChoice == AnalyticsUserChoice.denied) {
      return false;
    }

    switch (regionalRule) {
      case AnalyticsRegionalRule.unknown:
        return false;

      case AnalyticsRegionalRule.consentRequired:
        return userChoice == AnalyticsUserChoice.allowed;

      case AnalyticsRegionalRule.defaultAllowed:
        return true;
    }
  }
}
