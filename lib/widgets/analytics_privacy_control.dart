import 'package:flutter/material.dart';

import '../services/analytics_eligibility_policy.dart';
import '../services/device_analytics_preferences.dart';
import '../services/analytics_controller.dart';
import '../services/analytics_service.dart';

class AnalyticsPrivacyControl extends StatefulWidget {
  const AnalyticsPrivacyControl({super.key, this.enabled = true});

  final bool enabled;

  @override
  State<AnalyticsPrivacyControl> createState() =>
      _AnalyticsPrivacyControlState();
}

class _AnalyticsPrivacyControlState extends State<AnalyticsPrivacyControl> {
  AnalyticsUserChoice _choice = AnalyticsUserChoice.unset;

  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final choice = await DeviceAnalyticsPreferences.read();

      if (!mounted) return;

      setState(() {
        _choice = choice;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _save(bool allowed) async {
    if (_loading || !widget.enabled) return;

    setState(() => _loading = true);

    try {
      await AnalyticsController.updateDevicePreference(allowed);

      if (!mounted) return;

      setState(() {
        _choice = allowed
            ? AnalyticsUserChoice.allowed
            : AnalyticsUserChoice.denied;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() => _failed = true);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to save privacy preference. Please try again.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AnalyticsService.supported) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;

    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      child: ExpansionTile(
        leading: const Icon(Icons.privacy_tip_outlined),
        title: const Text('Privacy & Data Usage'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Choose whether to allow optional app usage '
              'measurement with Google Firebase Analytics '
              'on this device. Financial records are not '
              'included in our custom usage events. '
              'This choice does not affect your account '
              'or subscription.',
            ),
          ),
          SwitchListTile(
            title: const Text('Device Analytics Permission'),
            subtitle: Text(
              _failed
                  ? 'Preference unavailable. Please try again.'
                  : 'Analytics collection is currently disabled.',
            ),
            value: !_failed && _choice == AnalyticsUserChoice.allowed,
            onChanged: _loading || _failed || !widget.enabled ? null : _save,
          ),
          if (_failed)
            TextButton(
              onPressed: _loading ? null : _load,
              child: const Text('Try Again'),
            ),
        ],
      ),
    );
  }
}
