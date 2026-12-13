/// The demo mode switch.
///
/// Demo mode opens a made-up library. My own library is closed while it is on,
/// and the switch takes me straight back.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/demo/demo_library.dart';
import '../../core/i18n/strings.dart';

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
      appBar: AppBar(title: Text(tr('screen.settings.demo.screen.demo_mode'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.science_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('screen.settings.demo.screen.demo_mode_is_made_up_library'),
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
            title: Text(tr('screen.settings.demo.screen.use_the_demo_library')),
            subtitle: Text(
              on
                  ? tr('screen.settings.demo.screen.on_now_your_own_library_is')
                  : tr(
                      'screen.settings.demo.screen.off_now_your_own_library_is'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr('screen.settings.demo.screen.what_demo_mode_does'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          _Point(
            tr('screen.settings.demo.screen.it_makes_new_demo_library_every',
                <String, String>{'value1': '${DemoLibrary.workCount}'}),
          ),
          _Point(
            tr('screen.settings.demo.screen.it_keeps_the_demo_library_in'),
          ),
          _Point(
            tr('screen.settings.demo.screen.it_shows_label_at_the_top'),
          ),
          _Point(
            tr('screen.settings.demo.screen.it_sends_nothing_to_ao3_and'),
          ),
          _Point(
            tr('screen.settings.demo.screen.live_demo_mode_is_for_this'),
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
