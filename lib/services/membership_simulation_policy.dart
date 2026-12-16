enum MembershipSimulationMode { normal, free, premium, trial }

class MembershipSimulationPolicy {
  const MembershipSimulationPolicy._();

  static MembershipSimulationMode resolve({
    required MembershipSimulationMode requested,
    required bool authorized,
    required bool sessionReady,
    required bool sameAccount,
  }) {
    if (!authorized || !sessionReady || !sameAccount) {
      return MembershipSimulationMode.normal;
    }

    return requested;
  }

  static String displayPlan({
    required MembershipSimulationMode mode,
    required String actualPlan,
  }) {
    return switch (mode) {
      MembershipSimulationMode.normal => actualPlan,
      MembershipSimulationMode.free => 'Free',
      MembershipSimulationMode.premium => 'Premium',
      MembershipSimulationMode.trial => 'Trial',
    };
  }

  static bool hasLocalPremium({
    required MembershipSimulationMode mode,
    required bool actualPremium,
  }) {
    return switch (mode) {
      MembershipSimulationMode.normal => actualPremium,
      MembershipSimulationMode.free => false,
      MembershipSimulationMode.premium => true,
      MembershipSimulationMode.trial => true,
    };
  }

  static bool useTestBanner({required MembershipSimulationMode mode}) {
    return mode == MembershipSimulationMode.free;
  }

  static bool permitsTestAds({
    required MembershipSimulationMode mode,
    required bool authorized,
  }) {
    return authorized && mode == MembershipSimulationMode.free;
  }

  static bool permitsLiveAds({
    required MembershipSimulationMode mode,
    required bool actualAdsAllowed,
    required bool internalUser,
  }) {
    return mode == MembershipSimulationMode.normal &&
        actualAdsAllowed &&
        !internalUser;
  }

  static bool permitsCloudActions({
    required MembershipSimulationMode mode,
    required bool serverAuthorized,
  }) {
    return serverAuthorized && mode == MembershipSimulationMode.normal;
  }

  static bool permitsStoreActions({required MembershipSimulationMode mode}) {
    return mode == MembershipSimulationMode.normal;
  }
}
