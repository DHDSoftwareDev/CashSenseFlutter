import 'package:flutter_test/flutter_test.dart';

import 'package:cashsenseflutter/services/membership_simulation_policy.dart';

void main() {
  group('Production test ad authorization', () {
    for (final mode in MembershipSimulationMode.values) {
      for (final authorized in [true, false]) {
        test('Test ads: ${mode.name}, authorized=$authorized', () {
          expect(
            MembershipSimulationPolicy.permitsTestAds(
              mode: mode,
              authorized: authorized,
            ),
            authorized && mode == MembershipSimulationMode.free,
          );
        });
      }
    }
  });

  group('Membership simulation authorization', () {
    for (final mode in MembershipSimulationMode.values) {
      test('Authorized account can select ${mode.name}', () {
        expect(
          MembershipSimulationPolicy.resolve(
            requested: mode,
            authorized: true,
            sessionReady: true,
            sameAccount: true,
          ),
          mode,
        );
      });

      test('Unauthorized account cannot select ${mode.name}', () {
        expect(
          MembershipSimulationPolicy.resolve(
            requested: mode,
            authorized: false,
            sessionReady: true,
            sameAccount: true,
          ),
          MembershipSimulationMode.normal,
        );
      });
    }

    test('Account change resets simulation', () {
      expect(
        MembershipSimulationPolicy.resolve(
          requested: MembershipSimulationMode.premium,
          authorized: true,
          sessionReady: true,
          sameAccount: false,
        ),
        MembershipSimulationMode.normal,
      );
    });

    test('Unready session resets simulation', () {
      expect(
        MembershipSimulationPolicy.resolve(
          requested: MembershipSimulationMode.trial,
          authorized: true,
          sessionReady: false,
          sameAccount: true,
        ),
        MembershipSimulationMode.normal,
      );
    });
  });

  group('Membership features', () {
    test('Normal mode preserves actual plan', () {
      expect(
        MembershipSimulationPolicy.displayPlan(
          mode: MembershipSimulationMode.normal,
          actualPlan: 'Lifetime',
        ),
        'Lifetime',
      );
    });

    test('Free simulation removes local Premium access', () {
      expect(
        MembershipSimulationPolicy.hasLocalPremium(
          mode: MembershipSimulationMode.free,
          actualPremium: true,
        ),
        false,
      );
    });

    for (final mode in [
      MembershipSimulationMode.premium,
      MembershipSimulationMode.trial,
    ]) {
      test('${mode.name} grants simulated local Premium', () {
        expect(
          MembershipSimulationPolicy.hasLocalPremium(
            mode: mode,
            actualPremium: false,
          ),
          true,
        );
      });
    }
  });

  group('Advertising safety', () {
    for (final mode in MembershipSimulationMode.values) {
      test('Internal users never request live ads in ${mode.name}', () {
        expect(
          MembershipSimulationPolicy.permitsLiveAds(
            mode: mode,
            actualAdsAllowed: true,
            internalUser: true,
          ),
          false,
        );
      });

      test('Test banners match ${mode.name}', () {
        expect(
          MembershipSimulationPolicy.useTestBanner(mode: mode),
          mode == MembershipSimulationMode.free,
        );
      });

      test('Live ads respect ${mode.name}', () {
        expect(
          MembershipSimulationPolicy.permitsLiveAds(
            mode: mode,
            actualAdsAllowed: true,
            internalUser: false,
          ),
          mode == MembershipSimulationMode.normal,
        );
      });
    }
  });

  group('Backend and purchase protection', () {
    for (final mode in MembershipSimulationMode.values) {
      test('${mode.name} cannot bypass cloud authorization', () {
        expect(
          MembershipSimulationPolicy.permitsCloudActions(
            mode: mode,
            serverAuthorized: false,
          ),
          false,
        );
      });

      test('${mode.name} respects cloud access restrictions', () {
        expect(
          MembershipSimulationPolicy.permitsCloudActions(
            mode: mode,
            serverAuthorized: true,
          ),
          mode == MembershipSimulationMode.normal,
        );
      });

      test('${mode.name} respects store purchase restrictions', () {
        expect(
          MembershipSimulationPolicy.permitsStoreActions(mode: mode),
          mode == MembershipSimulationMode.normal,
        );
      });
    }
  });
}
