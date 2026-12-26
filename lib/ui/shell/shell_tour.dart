/// The short, skippable first-run tour of Home, the side rail and Sync.
library;

import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';

class ShellTourDialog extends StatefulWidget {
  const ShellTourDialog({super.key});

  /// Shows the tour. Always completes when it is closed or skipped.
  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext _) => const ShellTourDialog(),
    );
  }

  @override
  State<ShellTourDialog> createState() => _ShellTourDialogState();
}

class _ShellTourDialogState extends State<ShellTourDialog> {
  int _step = 0;

  static const List<String> _icons = <String>[
    'home',
    'rail',
    'sync',
    'tune',
  ];

  static const List<String> _titles = <String>[
    'shell.tour.step1.title',
    'shell.tour.step2.title',
    'shell.tour.step3.title',
    'shell.tour.step4.title',
  ];

  static const List<String> _bodies = <String>[
    'shell.tour.step1.body',
    'shell.tour.step2.body',
    'shell.tour.step3.body',
    'shell.tour.step4.body',
  ];

  IconData _icon(String name) {
    switch (name) {
      case 'home':
        return Icons.dashboard_customize_outlined;
      case 'rail':
        return Icons.view_sidebar_outlined;
      case 'sync':
        return Icons.sync;
      default:
        return Icons.tune;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int last = _titles.length - 1;
    return AlertDialog(
      key: const ValueKey<String>('shell-tour'),
      icon: Icon(_icon(_icons[_step]), size: 36),
      title: Text(tr(_titles[_step])),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(tr(_bodies[_step]), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (int i = 0; i < _titles.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _step
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('tour-skip'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('shell.tour.skip')),
        ),
        if (_step > 0)
          TextButton(
            key: const ValueKey<String>('tour-back'),
            onPressed: () => setState(() => _step--),
            child: Text(tr('shell.tour.back')),
          ),
        FilledButton(
          key: ValueKey<String>(_step == last ? 'tour-done' : 'tour-next'),
          onPressed: () {
            if (_step == last) {
              Navigator.of(context).pop();
            } else {
              setState(() => _step++);
            }
          },
          child:
              Text(tr(_step == last ? 'shell.tour.done' : 'shell.tour.next')),
        ),
      ],
    );
  }
}

/// Lets a screen open the tour again from Help or the rail menu.
Future<void> showShellTour(BuildContext context) =>
    ShellTourDialog.show(context);
