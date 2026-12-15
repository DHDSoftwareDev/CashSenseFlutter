import 'package:flutter_test/flutter_test.dart';
import 'package:cashsenseflutter/services/remote_config_policy.dart';
import 'package:cashsenseflutter/services/remote_config_service.dart';

void main() {
  test('Production Remote Config remains disabled', () {
    expect(RemoteConfigPolicy.productionApproved, isFalse);
  });

  test('Announcements are disabled by default', () {
    expect(RemoteConfigService.getBool('announcement_enabled'), isFalse);
  });

  test('Update notices are disabled by default', () {
    expect(RemoteConfigService.getBool('update_notice_enabled'), isFalse);
  });

  test('Announcement text is empty by default', () {
    expect(RemoteConfigService.getString('announcement_message'), isEmpty);
  });

  test('Premium entitlement is not remotely configurable', () {
    expect(RemoteConfigPolicy.isAllowedKey('premium_enabled'), isFalse);
  });

  test('Developer authorization is not remotely configurable', () {
    expect(RemoteConfigPolicy.isAllowedKey('developer_authorized'), isFalse);
  });

  test('Tester authorization is not remotely configurable', () {
    expect(RemoteConfigPolicy.isAllowedKey('tester_authorized'), isFalse);
  });

  test('Purchase verification is not remotely configurable', () {
    expect(RemoteConfigPolicy.isAllowedKey('purchase_verified'), isFalse);
  });

  test('Unknown keys return safe defaults', () {
    expect(RemoteConfigService.getBool('unknown'), isFalse);
    expect(RemoteConfigService.getString('unknown'), isEmpty);
  });

  test('Remote text is trimmed and length limited', () {
    expect(RemoteConfigPolicy.sanitizeText('  Hello  '), 'Hello');

    final longText = List.filled(600, 'x').join();

    expect(RemoteConfigPolicy.sanitizeText(longText).length, 500);
  });

  test('Production lock prevents fetching', () {
    expect(
      RemoteConfigPolicy.allowsFetch(
        productionApproved: false,
        privacyResolved: true,
        sessionReady: true,
        internalUser: false,
      ),
      isFalse,
    );
  });

  test('Unresolved privacy prevents fetching', () {
    expect(
      RemoteConfigPolicy.allowsFetch(
        productionApproved: true,
        privacyResolved: false,
        sessionReady: true,
        internalUser: false,
      ),
      isFalse,
    );
  });

  test('Unverified session prevents fetching', () {
    expect(
      RemoteConfigPolicy.allowsFetch(
        productionApproved: true,
        privacyResolved: true,
        sessionReady: false,
        internalUser: false,
      ),
      isFalse,
    );
  });

  test('Internal users are excluded from future production fetches', () {
    expect(
      RemoteConfigPolicy.allowsFetch(
        productionApproved: true,
        privacyResolved: true,
        sessionReady: true,
        internalUser: true,
      ),
      isFalse,
    );
  });

  test('Future eligible sessions satisfy fetch policy', () {
    expect(
      RemoteConfigPolicy.allowsFetch(
        productionApproved: true,
        privacyResolved: true,
        sessionReady: true,
        internalUser: false,
      ),
      isTrue,
    );
  });
}
