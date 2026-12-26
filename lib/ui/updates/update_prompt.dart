/// The question about a new version: "Update now" or "Later".
///
/// The same dialog is used when the app finds a newer version on its own and
/// when I press "Check for updates" in Settings, so both behave the same way.
library;

import 'package:flutter/material.dart';

import '../../core/updates/update_controller.dart';
import '../../core/updates/update_service.dart';
import '../../core/i18n/strings.dart';
import '../common/problem_notice.dart';

/// Watches the controller and opens the question when a newer version appears.
class UpdatePrompt extends StatefulWidget {
  const UpdatePrompt({
    super.key,
    required this.updates,
    required this.child,
  });

  final UpdateController updates;
  final Widget child;

  @override
  State<UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends State<UpdatePrompt> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_maybeShow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  @override
  void dispose() {
    widget.updates.removeListener(_maybeShow);
    super.dispose();
  }

  void _maybeShow() {
    if (!mounted || _open) {
      return;
    }
    final AppRelease? release = widget.updates.prompt;
    if (release == null) {
      return;
    }
    _open = true;
    showUpdateDialog(context, widget.updates).whenComplete(() {
      _open = false;
      widget.updates.dismissPrompt();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Shows the question for the newer version, if there is one.
Future<void> showUpdateDialog(
  BuildContext context,
  UpdateController updates,
) {
  final AppRelease? release = updates.available ?? updates.prompt;
  if (release == null) {
    return Future<void>.value();
  }
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) => _UpdateDialog(updates: updates),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.updates});

  final UpdateController updates;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _busy = false;
  String? _problem;
  bool _finished = false;

  Future<void> _install() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    final bool ok = await widget.updates.installNow();
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _finished = ok;
      _problem = ok ? null : widget.updates.message;
    });
    // The Android installer is open in front of the app, so the dialog closes
    // and the system asks me to confirm the install.
    if (ok && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppRelease release =
        widget.updates.available ?? widget.updates.prompt!;
    return AnimatedBuilder(
      animation: widget.updates,
      builder: (BuildContext context, Widget? child) {
        final bool downloading = widget.updates.downloading;
        return AlertDialog(
          title: Text(tr('screen.updates.update.prompt.version_value1_is_ready',
              <String, String>{'value1': release.version})),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    tr('screen.updates.update.prompt.you_have_version_value1',
                        <String, String>{'value1': widget.updates.version}),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (release.notes.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(release.notes),
                  ],
                  if (downloading) ...<Widget>[
                    const SizedBox(height: 14),
                    LinearProgressIndicator(value: widget.updates.progress),
                    const SizedBox(height: 6),
                    Text(widget.updates.message ??
                        tr('screen.updates.update.prompt.downloading')),
                  ],
                  if (_problem != null) ...<Widget>[
                    const SizedBox(height: 12),
                    ProblemNotice(
                      key: const ValueKey<String>('update-problem'),
                      problem: PlainProblem(
                        whatHappened: _problem!,
                        whatIsSafe: tr(
                            'screen.updates.update.prompt.the_version_you_have_still_works'),
                        whatToTry: tr('error.try.connection'),
                      ),
                      doing: tr('error.action.update'),
                    ),
                  ],
                  if (_finished && _problem == null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(widget.updates.message ?? ''),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    tr('screen.updates.update.prompt.updates_are_checked_on_github_your'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            if (!downloading)
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        Navigator.of(context).pop();
                      },
                child: Text(tr('screen.updates.update.prompt.later')),
              ),
            if (!downloading && !_finished)
              FilledButton(
                onPressed: _busy ? null : _install,
                child: Text(tr('screen.updates.update.prompt.update_now')),
              ),
            if (downloading)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(tr('screen.updates.update.prompt.please_wait')),
              ),
          ],
        );
      },
    );
  }
}
