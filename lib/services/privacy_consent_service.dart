import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

enum PrivacyConsentState { unknown, updating, resolved, failed }

class PrivacyConsentService {
  PrivacyConsentService._();

  static final state = ValueNotifier<PrivacyConsentState>(
    PrivacyConsentState.unknown,
  );

  static final privacyOptionsRequired = ValueNotifier<bool>(false);

  static Future<bool>? _pending;
  static bool _presentationAllowed = false;

  static void allowPresentation() {
    _presentationAllowed = true;
  }

  static void blockPresentation() {
    _presentationAllowed = false;
  }

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<bool> initialize() {
    if (!supported || !_presentationAllowed) {
      return Future.value(false);
    }

    if (state.value == PrivacyConsentState.resolved) {
      return Future.value(true);
    }

    final pending = _pending ??= Future<bool>.microtask(_updateConsent)
        .whenComplete(() {
          _pending = null;
        });

    return pending.timeout(const Duration(seconds: 20), onTimeout: () => false);
  }

  static Future<bool> _updateConsent() async {
    if (!_presentationAllowed) return false;

    state.value = PrivacyConsentState.updating;

    try {
      final completed = Completer<bool>();

      void finish(bool success) {
        if (!completed.isCompleted) {
          completed.complete(success);
        }
      }

      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () {
          if (completed.isCompleted) return;

          if (!_presentationAllowed) {
            finish(false);
            return;
          }

          ConsentForm.loadAndShowConsentFormIfRequired(
            (error) => finish(error == null),
          );
        },
        (_) => finish(false),
      );

      final success = await completed.future;

      privacyOptionsRequired.value =
          await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;

      state.value = success
          ? PrivacyConsentState.resolved
          : PrivacyConsentState.failed;

      return success;
    } catch (_) {
      state.value = PrivacyConsentState.failed;
      return false;
    }
  }

  static Future<bool> canRequestAds() async {
    if (!supported) return false;

    try {
      return await ConsentInformation.instance.canRequestAds();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> showPrivacyOptions() {
    if (!supported || !_presentationAllowed || _pending != null) {
      return Future.value(false);
    }

    if (!privacyOptionsRequired.value) {
      return Future.value(false);
    }

    final pending = Future<bool>.microtask(_showPrivacyOptions).whenComplete(
      () {
        _pending = null;
      },
    );

    _pending = pending;

    return pending.timeout(const Duration(seconds: 20), onTimeout: () => false);
  }

  static Future<bool> _showPrivacyOptions() async {
    if (!_presentationAllowed) return false;

    state.value = PrivacyConsentState.updating;

    try {
      final completed = Completer<bool>();

      ConsentForm.showPrivacyOptionsForm((error) {
        if (!completed.isCompleted) {
          completed.complete(error == null);
        }
      });

      final success = await completed.future;

      state.value = success
          ? PrivacyConsentState.resolved
          : PrivacyConsentState.failed;

      return success;
    } catch (_) {
      state.value = PrivacyConsentState.failed;
      return false;
    }
  }
}
