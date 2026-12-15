import 'analytics_eligibility_policy.dart';

class AnalyticsPreferencePolicy {
  AnalyticsPreferencePolicy._();

  static AnalyticsUserChoice resolve({
    required AnalyticsUserChoice deviceChoice,
    required AnalyticsUserChoice accountChoice,
    required AnalyticsAudience audience,
  }) {
    if (audience == AnalyticsAudience.internal ||
        audience == AnalyticsAudience.unknown) {
      return AnalyticsUserChoice.denied;
    }

    if (deviceChoice == AnalyticsUserChoice.denied) {
      return AnalyticsUserChoice.denied;
    }

    if (audience == AnalyticsAudience.guest) {
      return deviceChoice;
    }

    return accountChoice;
  }
}
