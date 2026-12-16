import 'package:flutter/foundation.dart';

/// Testing availability is controlled by verified account authorization.
class InternalTestingConfig {
  const InternalTestingConfig._();

  static const bool enabled = true;

  static const bool useTestAds = !kReleaseMode;
}
