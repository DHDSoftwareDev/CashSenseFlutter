import 'dart:async';

import 'package:flutter/foundation.dart';

import 'aws_api_service.dart';

class SecureAuthorizationService extends ChangeNotifier {
  SecureAuthorizationService._()
    : _fetchStatus = AwsApiService.fetchAccessStatus,
      _authorizeDeveloper = AwsApiService.authorizeDeveloper,
      _authorizeTester = AwsApiService.authorizeTester;

  @visibleForTesting
  SecureAuthorizationService.forTesting({
    required Future<Map<String, dynamic>> Function({
      required String expectedUserId,
    })
    fetchStatus,
    required Future<Map<String, dynamic>> Function({
      required String expectedUserId,
      required String accessCode,
    })
    authorizeDeveloper,
    required Future<Map<String, dynamic>> Function({
      required String expectedUserId,
      required String accessCode,
    })
    authorizeTester,
  }) : _fetchStatus = fetchStatus,
       _authorizeDeveloper = authorizeDeveloper,
       _authorizeTester = authorizeTester;

  final Future<Map<String, dynamic>> Function({required String expectedUserId})
  _fetchStatus;

  final Future<Map<String, dynamic>> Function({
    required String expectedUserId,
    required String accessCode,
  })
  _authorizeDeveloper;

  final Future<Map<String, dynamic>> Function({
    required String expectedUserId,
    required String accessCode,
  })
  _authorizeTester;

  static final SecureAuthorizationService instance =
      SecureAuthorizationService._();

  static const Duration refreshInterval = Duration(seconds: 45);

  static const Duration maximumLease = Duration(seconds: 120);

  String? _userId;

  bool _developerAuthorized = false;
  bool _testerAuthorized = false;

  DateTime? _testerExpiresAt;

  final Stopwatch _leaseClock = Stopwatch();

  final Stopwatch _refreshAttemptClock = Stopwatch();

  static const Duration failedRetryInterval = Duration(seconds: 15);

  Duration _leaseDuration = Duration.zero;
  DateTime? _leaseWallDeadline;

  Timer? _refreshTimer;

  bool _refreshing = false;

  int _generation = 0;

  String? get userId => _userId;

  bool get hasValidLease =>
      _leaseClock.isRunning &&
      _leaseClock.elapsed < _leaseDuration &&
      _leaseWallDeadline != null &&
      DateTime.now().isBefore(_leaseWallDeadline!);

  bool get developerAuthorized => hasValidLease && _developerAuthorized;

  bool get testerAuthorized =>
      hasValidLease &&
      _testerAuthorized &&
      _testerExpiresAt != null &&
      DateTime.now().isBefore(_testerExpiresAt!);

  bool get canUseTestingTools => developerAuthorized || testerAuthorized;

  bool get developerPremium => developerAuthorized;

  DateTime? get testerExpiresAt => testerAuthorized ? _testerExpiresAt : null;

  bool get isRefreshing => _refreshing;

  Future<void> start(String userId) async {
    if (userId.trim().isEmpty) {
      clearSession();
      throw StateError('A signed-in account is required.');
    }

    clearSession();

    _userId = userId;

    _refreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_userId == null) {
        return;
      }

      if (!hasValidLease && (_developerAuthorized || _testerAuthorized)) {
        _clearAuthorization();
        notifyListeners();
      }

      if (_testerAuthorized &&
          _testerExpiresAt != null &&
          !DateTime.now().isBefore(_testerExpiresAt!)) {
        _testerAuthorized = false;
        _testerExpiresAt = null;
        notifyListeners();
      }

      if (!_refreshing &&
          (!_refreshAttemptClock.isRunning ||
              _refreshAttemptClock.elapsed >= failedRetryInterval) &&
          (!_leaseClock.isRunning ||
              !hasValidLease ||
              _leaseClock.elapsed >= refreshInterval)) {
        unawaited(refresh());
      }
    });

    await refresh();
  }

  Future<void> refresh() async {
    final account = _userId;

    if (account == null || _refreshing) {
      return;
    }

    final generation = _generation;

    _refreshing = true;

    _refreshAttemptClock
      ..reset()
      ..start();

    // Keep refresh attempts bounded, including failed requests.
    if (!_leaseClock.isRunning) {
      _leaseClock.start();
    }

    final requestClock = Stopwatch()..start();

    try {
      final response = await _fetchStatus(expectedUserId: account);

      if (!_isCurrent(account, generation)) {
        return;
      }

      _applyResponse(response, requestClock.elapsed);
    } catch (_) {
      if (!_isCurrent(account, generation)) {
        return;
      }

      if (!hasValidLease) {
        _clearAuthorization();
      }
    } finally {
      if (_isCurrent(account, generation)) {
        _refreshing = false;
        notifyListeners();
      }
    }
  }

  Future<void> authorizeDeveloper(String code) async {
    await _authorize(code, developer: true);
  }

  Future<void> authorizeTester(String code) async {
    await _authorize(code, developer: false);
  }

  Future<void> _authorize(String code, {required bool developer}) async {
    final account = _userId;

    if (account == null) {
      throw StateError('Sign in before authorizing access.');
    }

    if (_refreshing) {
      throw StateError('Authorization is currently being checked.');
    }

    final generation = _generation;

    _refreshing = true;

    final requestClock = Stopwatch()..start();

    try {
      final response = developer
          ? await _authorizeDeveloper(expectedUserId: account, accessCode: code)
          : await _authorizeTester(expectedUserId: account, accessCode: code);

      if (!_isCurrent(account, generation)) {
        throw StateError('The signed-in account changed.');
      }

      _applyResponse(response, requestClock.elapsed);

      if (developer && !developerAuthorized) {
        throw StateError('Developer authorization was not confirmed.');
      }

      if (!developer && !testerAuthorized) {
        throw StateError('Tester authorization was not confirmed.');
      }
    } finally {
      if (_isCurrent(account, generation)) {
        _refreshing = false;
        notifyListeners();
      }
    }
  }

  bool _isCurrent(String account, int generation) {
    return _userId == account && _generation == generation;
  }

  void _applyResponse(Map<String, dynamic> response, Duration requestDuration) {
    if (response['ok'] != true) {
      _clearAuthorization();
      throw StateError('Authorization was not confirmed.');
    }

    final developer = response['developerAuthorized'];
    final tester = response['testerAuthorized'];
    final lease = response['leaseExpiresAt'];

    if (developer is! bool || tester is! bool || lease is! num) {
      _clearAuthorization();
      throw StateError('Invalid authorization response.');
    }

    final now = DateTime.now();

    final leaseEnd = DateTime.fromMillisecondsSinceEpoch(
      lease.toInt() * 1000,
      isUtc: true,
    );

    final remaining = leaseEnd.difference(now);

    final capped = remaining < maximumLease ? remaining : maximumLease;

    _leaseDuration = capped - requestDuration;

    if (_leaseDuration <= Duration.zero) {
      _clearAuthorization();
      throw StateError('Authorization lease expired.');
    }

    _developerAuthorized = developer;

    final testerUntil = response['testerAuthorizedUntil'];

    _testerExpiresAt = testerUntil is num
        ? DateTime.fromMillisecondsSinceEpoch(
            testerUntil.toInt() * 1000,
            isUtc: true,
          )
        : null;

    _testerAuthorized =
        tester && _testerExpiresAt != null && now.isBefore(_testerExpiresAt!);

    _leaseWallDeadline = DateTime.now().add(_leaseDuration);
    _leaseClock
      ..reset()
      ..start();

    notifyListeners();
  }

  void _clearAuthorization() {
    _developerAuthorized = false;
    _testerAuthorized = false;
    _testerExpiresAt = null;
    _leaseDuration = Duration.zero;
    _leaseWallDeadline = null;
  }

  void clearSession() {
    _generation++;

    _refreshTimer?.cancel();
    _refreshTimer = null;

    _userId = null;
    _refreshing = false;

    _refreshAttemptClock
      ..stop()
      ..reset();

    _leaseClock
      ..stop()
      ..reset();

    _clearAuthorization();

    notifyListeners();
  }
}
