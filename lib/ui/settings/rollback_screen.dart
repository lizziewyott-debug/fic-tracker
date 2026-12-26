/// Roll back to the version before the last update.
///
/// The screen is plain about the risk: an older app cannot read a library
/// changed by a newer one. The backup made before the update is restored
/// first, after one more backup of the current library.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/updates/rollback.dart';
import '../../core/updates/update_service.dart';
import '../common/problem_notice.dart';
import 'about_screen.dart';
import 'backup_screen.dart';

class RollbackScreen extends StatefulWidget {
  const RollbackScreen({
    super.key,
    this.inAppOverride,
    this.manualOverride,
  });

  /// Tests pass these to check the Windows and Android words on any machine.
  final bool? inAppOverride;
  final bool? manualOverride;

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const RollbackScreen(),
        ),
      );

  @override
  State<RollbackScreen> createState() => _RollbackScreenState();
}

class _RollbackScreenState extends State<RollbackScreen> {
  bool _loading = true;
  bool _busy = false;
  InstallRecord? _record;
  PlainProblem? _problem;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final InstallRecord? record =
        await rollbackForCurrentVersion(scope.settingsDao, scope.appVersion);
    if (!mounted) {
      return;
    }
    setState(() {
      _record = record;
      _loading = false;
    });
  }

  Future<void> _rollBack() async {
    final AppScope scope = AppScope.of(context);
    final InstallRecord? record = _record;
    if (_busy || record == null) {
      return;
    }
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('rollback.confirm.title')),
        content: Text(tr('rollback.confirm.body', <String, String>{
          'value1': record.fromVersion,
          'value2': record.toVersion,
        })),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('rollback-confirm-yes'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('rollback.start')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
      _message = null;
    });
    try {
      final UpdateService updates =
          UpdateService(currentVersion: scope.appVersion);
      final RollbackResult result = await RollbackService(
        backups: scope.backupService,
        settings: scope.settingsDao,
        updates: updates,
        downloadFolder: Directory(p.join(scope.rootFolder, 'updates')),
      ).rollBack();
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _message = tr('rollback.done', <String, String>{
          'value1': result.previousVersion,
        });
      });
    } on RollbackException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _problem = describeProblem(RollbackException(error.message),
            action: tr('error.action.rollback'));
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _problem = describeProblem(error, action: tr('error.action.rollback'));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final InstallRecord? record = _record;
    return Scaffold(
      appBar: AppBar(title: Text(tr('rollback.title'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                Text(
                  tr('rollback.explain_database'),
                  key: const ValueKey<String>('rollback-warning'),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                if (record == null)
                  Text(
                    tr('rollback.no_record'),
                    key: const ValueKey<String>('rollback-no-record'),
                  )
                else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            tr('rollback.from_to', <String, String>{
                              'value1': record.toVersion,
                              'value2': record.fromVersion,
                            }),
                            key: const ValueKey<String>('rollback-versions'),
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tr('rollback.backup_file', <String, String>{
                              'value1': p.basename(record.backupPath),
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                if (widget.inAppOverride ?? rollbackInAppPossible) ...<Widget>[
                  Text(
                    tr('rollback.windows_steps'),
                    key: const ValueKey<String>('rollback-steps'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey<String>('rollback-start'),
                    onPressed: (_busy || record == null) ? null : _rollBack,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.undo, size: 18),
                    label: Text(tr('rollback.start')),
                  ),
                ] else if (widget.manualOverride ??
                    rollbackNeedsManualReinstall) ...<Widget>[
                  Text(
                    tr('rollback.android_not_possible'),
                    key: const ValueKey<String>('rollback-android-limit'),
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('rollback.android_steps', <String, String>{
                      'value1':
                          record?.fromVersion ?? tr('rollback.earlier_release'),
                      'value2': '$kRepoUrl/releases',
                    }),
                    key: const ValueKey<String>('rollback-steps'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('rollback-open-backups'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext _) => const BackupScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(tr('rollback.open_backups')),
                  ),
                ] else
                  Text(
                    tr('rollback.other_platform'),
                    key: const ValueKey<String>('rollback-other'),
                  ),
                if (_message != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(_message!,
                      key: const ValueKey<String>('rollback-message')),
                ],
                if (_problem != null) ...<Widget>[
                  const SizedBox(height: 12),
                  ProblemNotice(
                    key: const ValueKey<String>('rollback-problem'),
                    problem: _problem!,
                    doing: tr('error.action.rollback'),
                  ),
                ],
              ],
            ),
    );
  }
}
