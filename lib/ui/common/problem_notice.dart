/// A plain-language problem box and the "Report a Problem" dialog.
///
/// Every problem says what happened, what is safe and what to try. The report
/// holds only the app version, the device type and those plain words. It is
/// copied to the clipboard so I can send it myself; nothing is sent on its own.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';

/// A short "Report a Problem" button.
class ReportProblemButton extends StatelessWidget {
  const ReportProblemButton({
    super.key,
    required this.problem,
    this.doing,
  });

  final PlainProblem problem;

  /// What I was trying to do, such as "checking for updates".
  final String? doing;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: key ?? const ValueKey<String>('report-problem'),
      onPressed: () =>
          showReportProblemDialog(context, problem: problem, doing: doing),
      icon: const Icon(Icons.flag_outlined, size: 18),
      label: Text(tr('error.report.button')),
    );
  }
}

/// Shows a problem with a plain message and a report button.
class ProblemNotice extends StatelessWidget {
  const ProblemNotice({
    super.key,
    required this.problem,
    this.doing,
    this.onRetry,
    this.compact = false,
  });

  final PlainProblem problem;
  final String? doing;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.all(compact ? 8 : 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        border:
            Border.all(color: theme.colorScheme.error.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.error_outline,
                  size: 20, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      problem.whatHappened,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(problem.whatIsSafe, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 3),
                    Text(problem.whatToTry, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              if (onRetry != null)
                FilledButton.tonalIcon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(tr('common.tryAgain')),
                ),
              ReportProblemButton(problem: problem, doing: doing),
            ],
          ),
        ],
      ),
    );
  }
}

/// Opens the report dialog with text the person can copy and send.
Future<void> showReportProblemDialog(
  BuildContext context, {
  required PlainProblem problem,
  String? doing,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) =>
        _ReportProblemDialog(problem: problem, doing: doing),
  );
}

class _ReportProblemDialog extends StatefulWidget {
  const _ReportProblemDialog({required this.problem, this.doing});

  final PlainProblem problem;
  final String? doing;

  @override
  State<_ReportProblemDialog> createState() => _ReportProblemDialogState();
}

class _ReportProblemDialogState extends State<_ReportProblemDialog> {
  bool _copied = false;

  String _platform() {
    if (Platform.isWindows) {
      return 'Windows';
    }
    if (Platform.isAndroid) {
      return 'Android';
    }
    if (Platform.isLinux) {
      return 'Linux';
    }
    if (Platform.isMacOS) {
      return 'macOS';
    }
    return 'other';
  }

  String _report(BuildContext context) {
    String version = '';
    final AppScope? scope =
        context.dependOnInheritedWidgetOfExactType<AppScope>();
    if (scope != null) {
      version = scope.appVersion;
    }
    final List<String> lines = <String>[
      tr('error.report.title'),
      if (version.isNotEmpty)
        tr('error.report.version', <String, String>{'value1': version}),
      tr('error.report.device', <String, String>{'value1': _platform()}),
      if (widget.doing != null && widget.doing!.trim().isNotEmpty)
        tr('error.report.doing',
            <String, String>{'value1': widget.doing!.trim()}),
      widget.problem.reportText,
    ];
    return lines.join('\n');
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    setState(() => _copied = true);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('error.report.copied'))));
  }

  @override
  Widget build(BuildContext context) {
    final String report = _report(context);
    return AlertDialog(
      title: Text(tr('error.report.button')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(tr('error.report.help')),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  report,
                  key: const ValueKey<String>('report-problem-text'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
              if (_copied) ...<Widget>[
                const SizedBox(height: 8),
                Text(tr('error.report.copied')),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('report-problem-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.close')),
        ),
        FilledButton.icon(
          key: const ValueKey<String>('report-problem-copy'),
          onPressed: () => _copy(report),
          icon: const Icon(Icons.copy, size: 18),
          label: Text(tr('error.report.copy')),
        ),
      ],
    );
  }
}
