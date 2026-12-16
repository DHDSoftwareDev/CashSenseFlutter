import '../services/analytics_service.dart';
// ignore_for_file: prefer_interpolation_to_compose_strings, use_build_context_synchronously, unused_import, unused_element, unused_local_variable

import '../services/account_operations.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../models/account.dart';
import '../models/bill.dart';
import '../models/category.dart';
import '../models/transaction.dart';
import '../providers/user_session_controller.dart';
import '../services/auto_backup_service.dart';
import '../services/database_service.dart';
import '../services/remote_sync_service.dart';

class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  final int _accountGeneration = AccountOperations.generation;
  bool _isRunning = false;
  String? _activeAction;
  String? _progress;

  void _start(String action, String progress) {
    setState(() {
      _isRunning = true;
      _activeAction = action;
      _progress = progress;
    });
  }

  void _finish() {
    if (mounted) {
      setState(() {
        _isRunning = false;
        _activeAction = null;
        _progress = null;
      });
    }
  }

  Future<void> _runBackup() {
    return AccountOperations.bind(
      _accountGeneration,
      () => AccountOperations.run(() async {
        _start('local', 'Preparing your local backup…');
        try {
          final jsonString = await AutoBackupService.buildBackupJsonString();
          if (!mounted) return;

          if (jsonString == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Backup failed'),
                backgroundColor: Colors.redAccent,
              ),
            );
            return;
          }

          final bytes = utf8.encode(jsonString);
          final bytesData = Uint8List.fromList(bytes);
          final timestamp = DateTime.now()
              .toIso8601String()
              .replaceAll(':', '-')
              .split('.')[0];
          final name = 'cashsense_backup_$timestamp.json';

          String filePath;
          if (Platform.isIOS) {
            final docsDir = await getApplicationDocumentsDirectory().timeout(
              const Duration(seconds: 15),
            );
            final dir = Directory('${docsDir.path}/CashSense');
            await dir
                .create(recursive: true)
                .timeout(const Duration(seconds: 15));
            filePath = '${dir.path}/$name';
          } else {
            final docsDir = await getApplicationDocumentsDirectory().timeout(
              const Duration(seconds: 15),
            );
            final dir = Directory('${docsDir.path}/CashSense');
            await dir
                .create(recursive: true)
                .timeout(const Duration(seconds: 15));
            filePath = '${dir.path}/$name';
          }

          final outFile = File(filePath);
          if (mounted) setState(() => _progress = 'Saving your local backup…');
          await outFile
              .writeAsBytes(bytesData, flush: true)
              .timeout(const Duration(seconds: 20));
          if (await outFile.readAsString().timeout(
                const Duration(seconds: 20),
              ) !=
              jsonString) {
            throw const FileSystemException(
              'The saved backup could not be verified.',
            );
          }

          unawaited(AnalyticsService.event('backup_completed'));

          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Backup saved: $filePath'),
              backgroundColor: Colors.blueGrey[400],
            ),
          );
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Backup error: $e'),
              backgroundColor: Colors.redAccent,
            ),
          );
        } finally {
          _finish();
        }
      }),
    );
  }

  Future<void> _restoreFromFile() {
    return AccountOperations.bind(_accountGeneration, () async {
      try {
        final result = await FilePicker.platform.pickFiles(
          dialogTitle: 'Select Backup File',
          type: FileType.custom,
          allowedExtensions: ['json'],
          withData: false,
        );

        if (result == null || result.files.single.path == null) return;

        final file = File(result.files.single.path!);
        final jsonString = await file.readAsString();
        await _performRestore(jsonString);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restore error: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    });
  }

  Future<void> _performRestore(String jsonData) {
    return AccountOperations.bind(_accountGeneration, () async {
      try {
        final decoded = jsonDecode(jsonData);
        if (decoded is! Map<String, dynamic>) {
          throw Exception('Invalid backup data format');
        }

        final backupData = decoded;
        if (!backupData.containsKey('version') ||
            !backupData.containsKey('transactions')) {
          throw Exception('Invalid backup data format');
        }

        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Confirm Restore'),
            content: const Text(
              'This will replace current data with the backup. Continue?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'Restore',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
        );

        if (confirmed != true) return;

        _start('restore', 'Restoring your backup…');
        final restored = await RemoteSyncService.restoreFromJson(jsonData);

        if (restored) {
          unawaited(AnalyticsService.event('restore_completed'));
        }

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Restore complete'),
            backgroundColor: Colors.blueGrey,
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restore failed: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      } finally {
        _finish();
      }
    });
  }

  Future<void> _restoreFromCloudBackup() {
    return AccountOperations.bind(_accountGeneration, () async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore Cloud Backup'),
          content: const Text(
            'This will replace current local data with your latest premium cloud backup. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      _start('cloudRestore', 'Downloading and validating your cloud backup…');
      try {
        final restored = await RemoteSyncService.restoreLatestCloudBackup(
          forceOverwrite: true,
        );

        if (restored) {
          unawaited(AnalyticsService.event('restore_completed'));
        }

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              restored
                  ? 'Cloud backup restored successfully'
                  : 'No cloud backup found for this account',
            ),
            backgroundColor: restored ? Colors.blueGrey : Colors.orange,
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Cloud restore failed: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      } finally {
        _finish();
      }
    });
  }

  Future<void> _backupToCloud() {
    return AccountOperations.bind(_accountGeneration, () async {
      _start('cloud', 'Checking access and uploading your backup…');
      try {
        final uploaded = await AutoBackupService.backupToCloud();

        if (uploaded) {
          unawaited(AnalyticsService.event('backup_completed'));
        }
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              uploaded
                  ? 'Cloud backup completed successfully'
                  : 'Cloud backup failed',
            ),
            backgroundColor: uploaded ? Colors.blueGrey : Colors.redAccent,
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Cloud backup failed: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      } finally {
        _finish();
      }
    });
  }

  BoxDecoration _sectionDecoration(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BoxDecoration(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: colorScheme.outlineVariant.withValues(alpha: 0.35),
      ),
    );
  }

  Widget _actionTile({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
    bool showProgress = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: colorScheme.primary, size: 22),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: colorScheme.onSurfaceVariant),
      ),
      trailing: showProgress
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              Icons.chevron_right_rounded,
              color: colorScheme.onSurfaceVariant,
            ),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final userSessionController = context.watch<UserSessionController>();
    final isPremium =
        userSessionController.isPremium &&
        !DatabaseService.isMembershipSimulated;

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        title: const Text(
          'Backup & Restore',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
        backgroundColor: colorScheme.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          if (_progress != null) ...[
            Semantics(liveRegion: true, child: Text(_progress!)),
            const SizedBox(height: 12),
          ],
          Text(
            'LOCAL BACKUP',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),

          Container(
            decoration: _sectionDecoration(context),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _actionTile(
                  context: context,
                  icon: Icons.backup_outlined,
                  title: 'Backup Data',
                  subtitle: 'Create a local backup file',
                  showProgress: _activeAction == 'local',
                  onTap: _isRunning ? null : _runBackup,
                ),
                Divider(
                  height: 1,
                  indent: 74,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
                _actionTile(
                  context: context,
                  icon: Icons.restore_rounded,
                  title: 'Restore Data',
                  showProgress: _activeAction == 'restore',
                  subtitle: 'Restore from a backup file',
                  onTap: _isRunning ? null : _restoreFromFile,
                ),
              ],
            ),
          ),

          if (isPremium) ...[
            const SizedBox(height: 24),

            Text(
              'CLOUD BACKUP',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 8),

            Container(
              decoration: _sectionDecoration(context),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _actionTile(
                    context: context,
                    icon: Icons.cloud_upload_outlined,
                    title: 'Backup to Cloud',
                    subtitle:
                        'Upload your current data to your premium cloud backup',
                    showProgress: _activeAction == 'cloud',
                    onTap: _isRunning ? null : _backupToCloud,
                  ),
                  Divider(
                    height: 1,
                    indent: 74,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                  _actionTile(
                    context: context,
                    icon: Icons.cloud_download_outlined,
                    title: 'Restore From Cloud Backup',
                    showProgress: _activeAction == 'cloudRestore',
                    subtitle:
                        'Replace this device with your latest premium backup',
                    onTap: _isRunning ? null : _restoreFromCloudBackup,
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),

          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.40,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 21,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Backups include transactions, categories, accounts, bills, payees, app settings, and bill occurrence statuses. Attachments are not included.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
