import 'dart:async';
import 'dart:io';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'account_storage.dart';
import 'account_operations.dart';
import 'database_service.dart';
import 'billing_service.dart';
import 'secure_authorization_service.dart';
import 'push_token_service.dart';
import 'bill_reminder_service.dart';
import 'user_auth_service.dart';
import 'home_screen_widget_service.dart';

class AccountSessionService {
  static String? _openedKey;
  static String? _preparedKey;
  static Future<void>? _transition;
  static bool _managedAuthChange = false;
  static bool _watching = false;
  static int _authorizationGeneration = 0;
  static Future<void> Function()? onProfileOpened;
  static void Function()? onProfileClosing;

  /// Never export or restore records with credentials for another profile.
  static Future<void> requireOpenedAccount() async {
    final key = await currentKey().timeout(const Duration(seconds: 15));
    if (key != _openedKey) {
      throw StateError(
        'The signed-in account and open records do not match. Sign out and sign in again.',
      );
    }
  }

  static Future<String> currentKey() async {
    final session = await Amplify.Auth.fetchAuthSession();
    if (!session.isSignedIn) {
      return AccountStorage.keyFor(null);
    }
    final user = await Amplify.Auth.getCurrentUser();
    if (user.userId.trim().isEmpty) {
      throw StateError('Missing authenticated account.');
    }
    return AccountStorage.keyFor(user.userId);
  }

  /// Called before changing Cognito, while outstanding work still has its
  /// original credentials. Authentication is never changed until it drains.
  static Future<void> beginAuthChange() async {
    if (_managedAuthChange || _transition != null) {
      throw StateError('An account change is already in progress.');
    }
    _managedAuthChange = true;
    try {
      await _pauseAccountWork();
    } catch (_) {
      _managedAuthChange = false;
      await _resumeAccountWork();
      rethrow;
    }
  }

  static Future<void> _pauseAccountWork() async {
    _authorizationGeneration++;
    DatabaseService.stopPaidVerification();
    SecureAuthorizationService.instance.clearSession();
    AccountOperations.pause();
    await BillingService.pauseForAccountChange();
    await PushTokenService.pauseForAccountChange();
    await HomeScreenWidgetService.lockForAccountChange();
    await AccountOperations.drain();
  }

  static Future<void> _resumeAccountWork() async {
    await refreshSecureAuthorization();
    AccountOperations.resume();
    await HomeScreenWidgetService.resumeForAccount();
    try {
      await BillingService.init();
    } catch (e) {
      debugPrint('Billing will retry initialization: $e');
    }
    BillingService.resumePendingPurchases();
  }

  static Future<void> finishAuthChange() async {
    try {
      await enforceCurrentAccount();
    } finally {
      _managedAuthChange = false;
    }
  }

  static Future<void> enforceCurrentAccount({bool force = false}) {
    final running = _transition;
    if (running != null) {
      return running;
    }
    // Publish the flight before the first authentication read can yield.
    final done = Completer<void>();
    final task = done.future;
    _transition = task;
    unawaited(() async {
      try {
        if (!force && await currentKey() == _openedKey) {
          if (AccountOperations.paused) {
            await _resumeAccountWork();
          }
        } else {
          await _switchProfile();
        }
        done.complete();
      } catch (e, stack) {
        done.completeError(e, stack);
      } finally {
        _transition = null;
      }
    }());
    return task;
  }

  static Future<void> _switchProfile() async {
    try {
      await _pauseAccountWork();
      // Remove all routes and providers before closing their Hive boxes.
      runApp(
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(body: Center(child: CircularProgressIndicator())),
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
      onProfileClosing?.call();
      onProfileClosing = null;
      await DatabaseService.closeForAccountChange();
      AccountOperations.nextGeneration();
      final profile = await prepare();
      await AccountOperations.maintain(
        () => DatabaseService.init(accountDirectory: profile.path),
      );
      await markProfileOpened();
      BillReminderService().resetForAccountChange();
      AccountOperations.resume();
      final mount = onProfileOpened;
      if (mount == null) {
        throw StateError('Account UI is unavailable.');
      }
      await mount();
      await HomeScreenWidgetService.resumeForAccount();
      BillingService.resumePendingPurchases();
    } catch (e, stack) {
      debugPrint('Account transition stopped: $e');
      debugPrintStack(stackTrace: stack);
      AccountOperations.pause();
      _showTransitionFailure();
      rethrow;
    }
  }

  static void _showTransitionFailure() {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'CashSense could not finish switching accounts. Your saved records have been kept.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () async {
                        try {
                          await enforceCurrentAccount(force: true);
                        } catch (_) {}
                      },
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static void watchSession() {
    if (_watching) {
      return;
    }
    _watching = true;
    Amplify.Hub.listen(HubChannel.Auth, (AuthHubEvent event) {
      if (event.type == AuthHubEventType.signedOut ||
          event.type == AuthHubEventType.sessionExpired) {
        _authorizationGeneration++;
        DatabaseService.stopPaidVerification();
        SecureAuthorizationService.instance.clearSession();
      }
      if (!_managedAuthChange &&
          (event.type == AuthHubEventType.signedIn ||
              event.type == AuthHubEventType.signedOut ||
              event.type == AuthHubEventType.sessionExpired)) {
        unawaited(
          enforceCurrentAccount().catchError((Object e) {
            debugPrint('Authentication transition failed: $e');
          }),
        );
      }
    });
  }

  static Future<Directory> prepare() async {
    if (!Amplify.isConfigured) {
      throw StateError(
        'Authentication is unavailable. Existing data was kept.',
      );
    }
    final key = await currentKey();
    final support = await getApplicationSupportDirectory();
    final store = AccountStorage(
      Directory('${support.path}/cashsense_accounts'),
    );
    final legacy = Directory('${support.path}/.hive');
    final oldLegacy = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/CashSense/.hive',
    );
    final original = await legacy.exists() ? legacy : oldLegacy;
    final recovery = File('${support.path}/cashsense_restore_recovery.json');
    final journal = await store.readBinding();
    // A binding or an explicit recovery request establishes ownership.
    // Unassigned shared files remain untouched; startup never asks the user
    // to choose an owner or guesses from the most recent login.
    await store.completeAuthorizedRecovery(key, original, recovery);
    if (journal != null &&
        journal['owner'] == key &&
        journal['state'] == 'copying') {
      await store.claim(key, original, recovery);
    }
    if (await currentKey() != key) {
      throw StateError('Account changed during startup.');
    }
    if (key != AccountStorage.keyFor(null)) {
      final user = await Amplify.Auth.getCurrentUser();
      if (await UserAuthService.getCurrentUserId() != user.userId) {
        await UserAuthService.logout();
      }
      final attributes = await Amplify.Auth.fetchUserAttributes();
      String attribute(AuthUserAttributeKey field) => attributes
          .where((a) => a.userAttributeKey == field)
          .map((a) => a.value)
          .join();
      await UserAuthService.saveUserInfo(
        userId: user.userId,
        email: attribute(AuthUserAttributeKey.email),
        displayName: attribute(AuthUserAttributeKey.name),
      );
    } else {
      await UserAuthService.logout();
    }
    _preparedKey = key;
    final profile = store.profile(key);
    await profile.create(recursive: true);
    return profile;
  }

  static Future<bool> hasUnassignedLegacyRecords() async {
    final key = await currentKey();
    if (key == AccountStorage.keyFor(null)) {
      return false;
    }
    final support = await getApplicationSupportDirectory();
    final store = AccountStorage(
      Directory('${support.path}/cashsense_accounts'),
    );
    if (await store.readBinding() != null) {
      return false;
    }
    final legacy = Directory('${support.path}/.hive');
    final old = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/CashSense/.hive',
    );
    return await legacy.exists() || await old.exists();
  }

  static Future<void> recoverLegacyForCurrentAccount(String expectedKey) async {
    if (expectedKey != _openedKey ||
        await currentKey() != expectedKey ||
        expectedKey == AccountStorage.keyFor(null)) {
      throw StateError('Sign in to the record owner before recovery.');
    }
    await beginAuthChange();
    try {
      if (await currentKey() != expectedKey) {
        throw StateError('Account changed before recovery.');
      }
      final support = await getApplicationSupportDirectory();
      final store = AccountStorage(
        Directory('${support.path}/cashsense_accounts'),
      );
      await store.authorizeRecovery(expectedKey);
    } catch (_) {
      await finishAuthChange();
      rethrow;
    }
    try {
      await enforceCurrentAccount(force: true);
    } finally {
      _managedAuthChange = false;
    }
  }

  static Future<void> markProfileOpened() async {
    if (_preparedKey == null || await currentKey() != _preparedKey) {
      throw StateError('Authentication changed while opening account storage.');
    }
    _openedKey = _preparedKey;
    await refreshSecureAuthorization();
  }

  static Future<void> refreshSecureAuthorization() async {
    final service = SecureAuthorizationService.instance;
    final generation = _authorizationGeneration;
    final opened = _openedKey;
    bool current() =>
        generation == _authorizationGeneration && opened == _openedKey;
    try {
      final session = await Amplify.Auth.fetchAuthSession().timeout(
        const Duration(seconds: 10),
      );
      if (!current()) return;
      if (!session.isSignedIn) {
        service.clearSession();
        if (opened == AccountStorage.keyFor(null)) {
          DatabaseService.confirmGuestAdsEligibility();
        } else {
          DatabaseService.stopPaidVerification();
        }
        return;
      }
      final user = await Amplify.Auth.getCurrentUser().timeout(
        const Duration(seconds: 10),
      );
      if (!current()) return;
      final accountId = user.userId;
      if (accountId.trim().isEmpty ||
          AccountStorage.keyFor(accountId) != opened) {
        DatabaseService.stopPaidVerification();
        service.clearSession();
        return;
      }
      DatabaseService.startPaidVerification(accountId);
      if (service.userId != accountId) {
        await service.start(accountId);
      } else {
        await service.refresh();
      }
    } catch (_) {
      if (current()) {
        service.clearSession();
        debugPrint('Secure authorization could not be confirmed.');
      }
    }
  }

  static Future<void> refreshMembershipOnResume() async {
    DatabaseService.recheckMembershipClock();
    if (_managedAuthChange || _transition != null || AccountOperations.paused) {
      return;
    }
    try {
      await enforceCurrentAccount();
      if (_managedAuthChange || AccountOperations.paused) return;
      await refreshSecureAuthorization();
      final account = SecureAuthorizationService.instance.userId;
      if (account != null) {
        await DatabaseService.refreshPaidEntitlement(account);
      }
    } catch (_) {
      debugPrint('Membership refresh deferred.');
    }
  }

  static void showStartupFailure() {
    runApp(
      const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'CashSense could not safely open this account. Your existing files were kept. Close the app and contact support before clearing data or reinstalling.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
