import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_operations.dart';
import 'analytics_controller.dart';
import 'analytics_service.dart';
import 'aws_api_service.dart';
import 'secure_authorization_service.dart';

class TechnicalTelemetryService {
  TechnicalTelemetryService._();

  static const _diagnosticsKey = 'cashsense_sanitized_diagnostics_consent_v1';

  static const _performanceKey = 'cashsense_sanitized_performance_consent_v1';

  static bool _diagnostics = false;
  static bool _performance = false;
  static bool _initialized = false;
  static bool _writing = false;
  static int _revision = 0;
  static bool _hooksInstalled = false;
  static bool _sendingDiagnostic = false;

  static Future<void>? _initialization;

  static DateTime? _lastDiagnostic;

  static bool get diagnosticsAllowed => _diagnostics;
  static bool get performanceAllowed => _performance;

  static bool get _eligible =>
      _initialized &&
      !_writing &&
      kReleaseMode &&
      AnalyticsService.supported &&
      AnalyticsController.telemetrySessionEligible;

  static Future<void> initialize() async {
    if (_initialized) return;

    final pending = _initialization;

    if (pending != null) {
      await pending;
      return;
    }

    final operation = _initialize();

    _initialization = operation;

    try {
      await operation;
    } finally {
      _initialization = null;
    }
  }

  static Future<void> _initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      _diagnostics = prefs.getBool(_diagnosticsKey) ?? false;
      _performance = prefs.getBool(_performanceKey) ?? false;
      _initialized = true;

      if (!_hooksInstalled) {
        _hooksInstalled = true;

        final previous = FlutterError.onError;

        FlutterError.onError = (details) {
          unawaited(diagnostic('unexpected_error'));

          if (previous != null) {
            previous(details);
          } else {
            FlutterError.presentError(details);
          }
        };
      }
    } catch (_) {
      _diagnostics = false;
      _performance = false;
      _initialized = false;
    }
  }

  static Future<void> setPreference({
    required bool diagnostics,
    required bool allowed,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    if (!_initialized || _writing) {
      throw StateError('Privacy preferences unavailable.');
    }

    _writing = true;
    _revision++;

    if (diagnostics) {
      _diagnostics = false;
    } else {
      _performance = false;
    }

    try {
      final prefs = await SharedPreferences.getInstance();

      final saved = await prefs.setBool(
        diagnostics ? _diagnosticsKey : _performanceKey,
        allowed,
      );

      if (!saved) {
        throw StateError('Unable to save privacy preference.');
      }

      if (diagnostics) {
        _diagnostics = allowed;
      } else {
        _performance = allowed;
      }
    } finally {
      _writing = false;
    }
  }

  static Future<void> _send(
    Map<String, dynamic> payload, {
    required bool diagnostics,
    int? expectedGeneration,
    int? expectedRevision,
    int? expectedPrivacyRevision,
  }) async {
    final auth = SecureAuthorizationService.instance;
    final account = auth.userId;
    final generation = AccountOperations.generation;
    final revision = _revision;
    final privacyRevision = AnalyticsController.privacyRevision;

    bool current() =>
        _eligible &&
        account != null &&
        account == auth.userId &&
        generation == AccountOperations.generation &&
        revision == _revision &&
        privacyRevision == AnalyticsController.privacyRevision &&
        (expectedGeneration == null || generation == expectedGeneration) &&
        (expectedRevision == null || revision == expectedRevision) &&
        (expectedPrivacyRevision == null ||
            privacyRevision == expectedPrivacyRevision) &&
        (diagnostics ? _diagnostics : _performance);

    if (!current() || account == null) return;

    try {
      await AwsApiService.sendTelemetry(
        expectedUserId: account,
        stillAllowed: current,
        payload: payload,
      );
    } catch (_) {
      // Optional telemetry must not interrupt app operations.
    }
  }

  static Future<void> diagnostic(String code) async {
    const allowed = {
      'startup_failed',
      'database_failed',
      'backup_failed',
      'restore_failed',
      'sync_failed',
      'unexpected_error',
    };

    if (!_eligible ||
        !_diagnostics ||
        !allowed.contains(code) ||
        _sendingDiagnostic) {
      return;
    }

    final now = DateTime.now();

    if (_lastDiagnostic != null &&
        now.difference(_lastDiagnostic!) < const Duration(minutes: 1)) {
      return;
    }

    _lastDiagnostic = now;
    _sendingDiagnostic = true;

    try {
      await _send({
        'kind': 'diagnostic',
        'consent': true,
        'errorCode': code,
      }, diagnostics: true);
    } finally {
      _sendingDiagnostic = false;
    }
  }

  static Future<T> measure<T>(
    String operation,
    Future<T> Function() action,
  ) async {
    const allowed = {
      'app_startup',
      'dashboard_load',
      'local_database_open',
      'backup',
      'restore',
      'device_sync',
      'report_load',
    };

    if (!_eligible || !_performance || !allowed.contains(operation)) {
      return action();
    }

    final generation = AccountOperations.generation;
    final revision = _revision;
    final privacyRevision = AnalyticsController.privacyRevision;
    final watch = Stopwatch()..start();

    try {
      return await action();
    } finally {
      watch.stop();

      if (watch.elapsedMilliseconds <= 300000) {
        unawaited(
          _send(
            {
              'kind': 'performance',
              'consent': true,
              'operation': operation,
              'durationMs': watch.elapsedMilliseconds,
            },
            diagnostics: false,
            expectedGeneration: generation,
            expectedRevision: revision,
            expectedPrivacyRevision: privacyRevision,
          ),
        );
      }
    }
  }
}
