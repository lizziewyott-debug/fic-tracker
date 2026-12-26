/// The self-test screen: what was checked, whether it passed, and what to do.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/safety/health_check.dart';
import '../../theme/palettes.dart';
import '../../core/i18n/strings.dart';
import '../common/problem_notice.dart';

class HealthCheckScreen extends StatefulWidget {
  const HealthCheckScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const HealthCheckScreen()));

  @override
  State<HealthCheckScreen> createState() => _HealthCheckScreenState();
}

class _HealthCheckScreenState extends State<HealthCheckScreen> {
  HealthReport? _report;
  String? _error;
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_report == null && _error == null && !_running) {
      _run();
    }
  }

  /// Shows what the fix will do, then does it only if I press its button.
  Future<void> _applyFix(HealthFix fix) async {
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(fix.label),
        content: Text(fix.preview),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('health-fix-yes'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(fix.label),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    setState(() => _running = true);
    try {
      final HealthFixResult result = await HealthFixer(
        database: scope.database,
        backups: scope.backupService,
        works: scope.workDao,
      ).apply(fix);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.message)));
      if (result.changed) {
        scope.libraryRevision.value++;
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                describeProblem(error, action: tr('error.action.health_fix'))
                    .message)));
      }
    }
    if (mounted) {
      await _run();
    }
  }

  Future<void> _run() async {
    final AppScope scope = AppScope.of(context);
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final HealthReport report = await HealthCheck(
              database: scope.database, backups: scope.backupService)
          .run();
      if (!mounted) {
        return;
      }
      setState(() {
        _report = report;
        _running = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = describeProblem(error, action: tr('error.action.health_check'))
            .message;
        _running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final HealthReport? report = _report;
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.help.health'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('screen.settings.health.check.screen.this_reads_only_it_checks_the'),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              FilledButton.icon(
                key: const ValueKey<String>('health-run'),
                onPressed: _running ? null : _run,
                icon: _running
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.play_arrow, size: 18),
                label: Text(_running
                    ? tr('screen.work.work.gone.card.checking')
                    : tr('screen.settings.health.check.screen.run_again')),
              ),
            ],
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            ProblemNotice(
              key: const ValueKey<String>('health-error'),
              problem: PlainProblem(
                whatHappened: _error!,
                whatIsSafe: tr('error.safe.library'),
                whatToTry: tr('error.try.check_again'),
              ),
              doing: tr('error.action.health_check'),
              onRetry: _running ? null : _run,
            ),
          ],
          if (report != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              report.allGood
                  ? tr('screen.settings.health.check.screen.all_checks_passed')
                  : tr(
                      'screen.settings.health.check.screen.value1_check_failed_value2_need_look',
                      <String, String>{
                          'value1': '${report.failures}',
                          'value2': '${report.warnings}'
                        }),
              key: const ValueKey<String>('health-summary'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: report.allGood ? palette.text : palette.primary,
              ),
            ),
            const SizedBox(height: 8),
            for (final HealthLine line in report.lines)
              Card(
                color: palette.surface,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  key: ValueKey<String>('health-${line.title}'),
                  trailing: line.fix == null
                      ? null
                      : TextButton(
                          key: ValueKey<String>('health-fix-${line.title}'),
                          onPressed:
                              _running ? null : () => _applyFix(line.fix!),
                          child: Text(line.fix!.label),
                        ),
                  leading: Icon(
                    switch (line.state) {
                      CheckState.pass => Icons.check_circle,
                      CheckState.warn => Icons.info_outline,
                      CheckState.fail => Icons.error_outline,
                    },
                    color: switch (line.state) {
                      CheckState.pass => palette.text,
                      CheckState.warn => palette.mutedText,
                      CheckState.fail => palette.primary,
                    },
                  ),
                  title: Text(line.title,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(line.advice.isEmpty
                      ? line.detail
                      : tr(
                          'screen.settings.health.check.screen.value1_what_to_do_value2',
                          <String, String>{
                              'value1': line.detail,
                              'value2': line.advice
                            })),
                  isThreeLine: line.advice.isNotEmpty,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
