import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:cashsenseflutter/services/secure_authorization_service.dart';

Map<String, dynamic> status({
  bool developer = false,
  bool tester = false,
  int? testerUntil,
  int leaseSeconds = 120,
}) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  return {
    'ok': true,
    'developerAuthorized': developer,
    'developerPermanent': developer,
    'testerAuthorized': tester,
    'testerAuthorizedUntil': tester ? testerUntil ?? now + 2592000 : null,
    'refreshAfterSeconds': 45,
    'leaseExpiresAt': now + leaseSeconds,
  };
}

void main() {
  late SecureAuthorizationService service;

  late Map<String, dynamic> currentStatus;

  late bool unavailable;

  late Completer<Map<String, dynamic>>? pending;

  late int requestCount;

  setUp(() {
    currentStatus = status();
    unavailable = false;
    pending = null;
    requestCount = 0;

    service = SecureAuthorizationService.forTesting(
      fetchStatus: ({required expectedUserId}) async {
        requestCount++;

        if (unavailable) {
          throw StateError('Network unavailable');
        }

        if (pending != null) {
          return pending!.future;
        }

        return currentStatus;
      },
      authorizeDeveloper:
          ({required expectedUserId, required accessCode}) async {
            if (accessCode != 'valid-developer') {
              throw StateError('Invalid developer code');
            }

            currentStatus = status(developer: true);

            return currentStatus;
          },
      authorizeTester: ({required expectedUserId, required accessCode}) async {
        if (accessCode != 'valid-tester') {
          throw StateError('Invalid tester code');
        }

        currentStatus = status(tester: true);

        return currentStatus;
      },
    );
  });

  tearDown(() {
    service.clearSession();
    service.dispose();
  });

  test('Free user has no elevated authorization', () async {
    await service.start('account-a');

    expect(service.developerAuthorized, isFalse);
    expect(service.testerAuthorized, isFalse);
    expect(service.developerPremium, isFalse);
    expect(service.canUseTestingTools, isFalse);
  });

  test('Verified Developer receives Premium', () async {
    currentStatus = status(developer: true);

    await service.start('account-a');

    expect(service.developerAuthorized, isTrue);
    expect(service.developerPremium, isTrue);
    expect(service.canUseTestingTools, isTrue);
  });

  test('Tester authorization alone does not grant Premium', () async {
    currentStatus = status(tester: true);

    await service.start('account-a');

    expect(service.testerAuthorized, isTrue);
    expect(service.developerPremium, isFalse);
    expect(service.canUseTestingTools, isTrue);
  });

  test('Valid Developer code activates authorization', () async {
    await service.start('account-a');

    await service.authorizeDeveloper('valid-developer');

    expect(service.developerAuthorized, isTrue);
    expect(service.developerPremium, isTrue);
  });

  test('Valid Tester code activates testing tools only', () async {
    await service.start('account-a');

    await service.authorizeTester('valid-tester');

    expect(service.testerAuthorized, isTrue);
    expect(service.canUseTestingTools, isTrue);
    expect(service.developerPremium, isFalse);
  });

  test('Invalid Developer code does not grant Premium', () async {
    await service.start('account-a');

    await expectLater(
      service.authorizeDeveloper('incorrect'),
      throwsStateError,
    );

    expect(service.developerPremium, isFalse);
  });

  test('Invalid Tester code does not grant access', () async {
    await service.start('account-a');

    await expectLater(service.authorizeTester('incorrect'), throwsStateError);

    expect(service.testerAuthorized, isFalse);
  });

  test('Expired Tester authorization is rejected', () async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    currentStatus = status(tester: true, testerUntil: now - 60);

    await service.start('account-a');

    expect(service.testerAuthorized, isFalse);
    expect(service.canUseTestingTools, isFalse);
  });

  test('Developer revocation removes Premium', () async {
    currentStatus = status(developer: true);

    await service.start('account-a');

    expect(service.developerPremium, isTrue);

    currentStatus = status();

    await service.refresh();

    expect(service.developerPremium, isFalse);
  });

  test('Tester revocation removes testing access', () async {
    currentStatus = status(tester: true);

    await service.start('account-a');

    currentStatus = status();

    await service.refresh();

    expect(service.testerAuthorized, isFalse);
  });

  test('Account switching clears previous Developer access', () async {
    currentStatus = status(developer: true);

    await service.start('account-a');

    currentStatus = status();

    await service.start('account-b');

    expect(service.userId, 'account-b');
    expect(service.developerPremium, isFalse);
  });

  test('Logout clears all authorization', () async {
    currentStatus = status(developer: true, tester: true);

    await service.start('account-a');

    service.clearSession();

    expect(service.userId, isNull);
    expect(service.developerAuthorized, isFalse);
    expect(service.testerAuthorized, isFalse);
  });

  test('Late response after logout is ignored', () async {
    pending = Completer<Map<String, dynamic>>();

    final request = service.start('account-a');

    service.clearSession();

    pending!.complete(status(developer: true));

    await request;

    expect(service.userId, isNull);
    expect(service.developerPremium, isFalse);
  });

  test('Expired authorization lease is rejected', () async {
    currentStatus = status(developer: true, leaseSeconds: -10);

    await service.start('account-a');

    expect(service.hasValidLease, isFalse);
    expect(service.developerPremium, isFalse);
  });

  test('Malformed AWS response is rejected', () async {
    currentStatus = {...status(developer: true), 'developerAuthorized': 'true'};

    await service.start('account-a');

    expect(service.developerPremium, isFalse);
  });

  test('Unsuccessful response cannot grant Premium', () async {
    currentStatus = {...status(developer: true), 'ok': false};

    await service.start('account-a');

    expect(service.developerPremium, isFalse);
  });

  test('Network failure without verification stays Free', () async {
    unavailable = true;

    await service.start('account-a');

    expect(service.developerPremium, isFalse);
    expect(service.testerAuthorized, isFalse);
  });

  test('Temporary network failure preserves valid lease', () async {
    currentStatus = status(developer: true);

    await service.start('account-a');

    unavailable = true;

    await service.refresh();

    expect(service.developerPremium, isTrue);
    expect(service.hasValidLease, isTrue);
  });

  test('Starting a new session revalidates authorization', () async {
    await service.start('account-a');

    expect(requestCount, 1);

    service.clearSession();

    await service.start('account-a');

    expect(requestCount, 2);
  });
}
