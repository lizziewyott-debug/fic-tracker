/// A speed and memory check with 10,000 made-up fics in a temporary folder.
library;

import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../core/performance/performance_check.dart';
import '../common/problem_notice.dart';

class PerformanceCheckScreen extends StatefulWidget {
  const PerformanceCheckScreen({
    super.key,
    this.ficCount = 10000,
    this.runCheck,
  });

  /// Tests pass a smaller number so a screen can open quickly.
  final int ficCount;

  /// Tests pass their own result so the screen can be checked quickly.
  final Future<PerformanceResult> Function(int ficCount)? runCheck;

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const PerformanceCheckScreen(),
        ),
      );

  @override
  State<PerformanceCheckScreen> createState() => _PerformanceCheckScreenState();
}

class _PerformanceCheckScreenState extends State<PerformanceCheckScreen> {
  bool _running = false;
  PerformanceResult? _result;
  PlainProblem? _problem;

  Future<void> _run() async {
    if (_running) {
      return;
    }
    setState(() {
      _running = true;
      _problem = null;
      _result = null;
    });
    try {
      final PerformanceResult result = await (widget.runCheck ??
          (int count) => runPerformanceCheck(ficCount: count))(widget.ficCount);
      if (!mounted) {
        return;
      }
      setState(() {
        _result = result;
        _running = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _problem = describeProblem(error,
            action: tr('error.action.performance_check'));
        _running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PerformanceResult? result = _result;
    return Scaffold(
      appBar: AppBar(title: Text(tr('performance.title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(tr('performance.explain',
              <String, String>{'value1': '${widget.ficCount}'})),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey<String>('performance-run'),
              onPressed: _running ? null : _run,
              icon: _running
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.speed, size: 18),
              label: Text(
                  _running ? tr('performance.running') : tr('performance.run')),
            ),
          ),
          if (_problem != null) ...<Widget>[
            const SizedBox(height: 12),
            ProblemNotice(
              key: const ValueKey<String>('performance-problem'),
              problem: _problem!,
              doing: tr('error.action.performance_check'),
              onRetry: _run,
            ),
          ],
          if (result != null) ...<Widget>[
            const SizedBox(height: 14),
            Text(
              result.startupFast && result.memoryStable
                  ? tr('performance.summary_ok')
                  : tr('performance.summary_slow'),
              key: const ValueKey<String>('performance-summary'),
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            _Line(
              key: const ValueKey<String>('performance-open'),
              label: tr('performance.open'),
              value: '${result.openMs} ms',
            ),
            _Line(
              key: const ValueKey<String>('performance-page'),
              label: tr('performance.first_page'),
              value: '${result.firstPageMs} ms',
            ),
            _Line(
              key: const ValueKey<String>('performance-count'),
              label: tr('performance.count'),
              value: '${result.countMs} ms',
            ),
            _Line(
              key: const ValueKey<String>('performance-all'),
              label: tr('performance.all'),
              value: '${result.allMs} ms',
            ),
            _Line(
              key: const ValueKey<String>('performance-memory'),
              label: tr('performance.memory'),
              value: _mb(result.rssDeltaBytes),
            ),
            _Line(
              key: const ValueKey<String>('performance-temp'),
              label: tr('performance.temp'),
              value: result.tempDeleted
                  ? tr('performance.temp_deleted')
                  : tr('performance.temp_left'),
            ),
            _Line(
              key: const ValueKey<String>('performance-count-fics'),
              label: tr('performance.fics'),
              value: '${result.ficCount}',
            ),
          ],
          const SizedBox(height: 12),
          Text(
            tr('performance.safe_note'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  String _mb(int bytes) {
    final double mb = bytes / (1024 * 1024);
    return tr(
        'performance.mb', <String, String>{'value1': mb.toStringAsFixed(1)});
  }
}

class _Line extends StatelessWidget {
  const _Line({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
