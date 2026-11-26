import 'package:flutter/material.dart';

/// Production uses banners only. Native ad diagnostics are separate.
class NativeAdWidget extends StatelessWidget {
  const NativeAdWidget({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
