/// The demo mode switch.
///
/// Demo mode opens a made-up library. My own library is closed while it is on,
/// and the switch takes me straight back.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/demo/demo_library.dart';

class DemoModeScreen extends StatelessWidget {
  const DemoModeScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const DemoModeScreen(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final AppScope scope = AppScope.of(context);
    final bool on = scope.demoMode;
    final Future<void> Function()? leave = scope.onLeaveDemo;
    final Future<void> Function()? enter = scope.onEnterDemo;
    final bool canSwitch = leave != null && enter != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Demo mode')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Row(
                children: <Widget>[
                  Icon(Icons.science_outlined),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Demo mode is a made-up library. Use it for screenshots, '
                      'a tutorial or a bug report. Your own works, notes and '
                      'files are not opened while it is on.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            key: const ValueKey<String>('demo-switch'),
            value: on,
            onChanged: canSwitch
                ? (bool value) {
                    if (value == on) {
                      return;
                    }
                    Navigator.of(context).pop();
                    if (value) {
                      enter();
                    } else {
                      leave();
                    }
                  }
                : null,
            title: const Text('Use the demo library'),
            subtitle: Text(
              on
                  ? 'On now. Your own library is closed.'
                  : 'Off now. Your own library is open.',
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'What demo mode does:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          const _Point(
            'It makes a new demo library every time you turn it on, with '
            '${DemoLibrary.workCount} made-up works by made-up authors.',
          ),
          const _Point(
            'It keeps the demo library in a folder of its own, apart from '
            'every profile.',
          ),
          const _Point(
            'It shows a label at the top of the window the whole time, so a '
            'screenshot cannot be mistaken for a real library.',
          ),
          const _Point(
            'It sends nothing to AO3 and changes no bookmark. A sync in demo '
            'mode stays in the demo library.',
          ),
          const _Point(
            'Live demo mode is for this session only. Close the app and it '
            'starts in your own library again.',
          ),
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('•  '),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
