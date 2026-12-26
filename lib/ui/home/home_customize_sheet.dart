/// The Customize Home sheet: show, hide, resize, reorder and reset widgets,
/// and switch on compact or e-ink mode. The layout is saved per profile.
library;

import 'package:flutter/material.dart';

import '../../core/home/home_layout.dart';
import '../../core/i18n/strings.dart';

class HomeCustomizeResult {
  const HomeCustomizeResult({required this.layout, required this.prefs});

  final HomeLayout layout;
  final HomePreferences prefs;
}

Future<HomeCustomizeResult?> showHomeCustomizeSheet(
  BuildContext context, {
  required HomeLayout layout,
  required HomePreferences prefs,
}) {
  return showModalBottomSheet<HomeCustomizeResult>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) =>
        _HomeCustomizeSheet(initialLayout: layout, initialPrefs: prefs),
  );
}

class _HomeCustomizeSheet extends StatefulWidget {
  const _HomeCustomizeSheet({
    required this.initialLayout,
    required this.initialPrefs,
  });

  final HomeLayout initialLayout;
  final HomePreferences initialPrefs;

  @override
  State<_HomeCustomizeSheet> createState() => _HomeCustomizeSheetState();
}

class _HomeCustomizeSheetState extends State<_HomeCustomizeSheet> {
  late HomeLayout _layout = widget.initialLayout;
  late HomePreferences _prefs = widget.initialPrefs;

  void _move(HomeWidgetId id, int delta) {
    final int at =
        _layout.widgets.indexWhere((HomeWidgetConfig w) => w.id == id);
    final int target = at + delta;
    if (at < 0 || target < 0 || target >= _layout.widgets.length) {
      return;
    }
    setState(() => _layout = _layout.moved(id, target));
  }

  void _reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _layout.widgets.length) {
      return;
    }
    int target = newIndex;
    if (target > oldIndex) {
      target -= 1;
    }
    final HomeWidgetId id = _layout.widgets[oldIndex].id;
    setState(() => _layout = _layout.moved(id, target));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return FractionallySizedBox(
      heightFactor: 0.94,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(tr('home.customize.title'),
                        style: theme.textTheme.titleLarge),
                  ),
                  FilledButton(
                    key: const ValueKey<String>('home-customize-done'),
                    onPressed: () => Navigator.of(context).pop(
                      HomeCustomizeResult(layout: _layout, prefs: _prefs),
                    ),
                    child: Text(tr('common.done')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                header: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(tr('home.customize.note'),
                        style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const ValueKey<String>('home-pref-compact'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('home.customize.compact')),
                      subtitle: Text(tr('home.customize.compact_note')),
                      value: _prefs.compact,
                      onChanged: (bool on) => setState(() {
                        _prefs = _prefs.copyWith(compact: on);
                      }),
                    ),
                    SwitchListTile(
                      key: const ValueKey<String>('home-pref-eink'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('home.customize.eink')),
                      subtitle: Text(tr('home.customize.eink_note')),
                      value: _prefs.eInk,
                      onChanged: (bool on) => setState(() {
                        _prefs = _prefs.copyWith(eInk: on);
                      }),
                    ),
                    SwitchListTile(
                      key: const ValueKey<String>('home-pref-hide-titles'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('home.customize.hide_titles')),
                      subtitle: Text(tr('home.customize.hide_titles_note')),
                      value: _prefs.hideTitles,
                      onChanged: (bool on) => setState(() {
                        _prefs = _prefs.copyWith(hideTitles: on);
                      }),
                    ),
                    SwitchListTile(
                      key: const ValueKey<String>('home-pref-content-mix'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('home.customize.hide_content_mix')),
                      subtitle:
                          Text(tr('home.customize.hide_content_mix_note')),
                      value: _prefs.contentMixHidden,
                      onChanged: (bool on) => setState(() {
                        _prefs = _prefs.copyWith(contentMixHidden: on);
                      }),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey<String>('home-reset-layout'),
                            onPressed: () => setState(() {
                              _layout = HomeLayout.defaults();
                            }),
                            icon: const Icon(Icons.restart_alt, size: 18),
                            label: Text(tr('home.customize.reset')),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(tr('home.customize.widgets'),
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                  ],
                ),
                itemCount: _layout.widgets.length,
                onReorder: _reorder,
                itemBuilder: (BuildContext context, int index) {
                  final HomeWidgetConfig config = _layout.widgets[index];
                  final int visibleCount = _layout.visibleWidgets.length;
                  final int visibleIndex =
                      _layout.visibleIds.indexOf(config.id);
                  return Card(
                    key: ValueKey<String>('home-customize-${config.id.key}'),
                    margin: const EdgeInsets.only(bottom: 6),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                      child: Row(
                        children: <Widget>[
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  tr(config.id.titleKey),
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  visibleCount == 0
                                      ? ''
                                      : tr(
                                          'home.customize.order_note',
                                          <String, String>{
                                              'value1':
                                                  '${visibleIndex < 0 ? '-' : visibleIndex + 1}',
                                              'value2': '$visibleCount',
                                            }),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            key: ValueKey<String>(
                                'home-customize-up-${config.id.key}'),
                            tooltip: tr('home.customize.move_up'),
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                index == 0 ? null : () => _move(config.id, -1),
                            icon: const Icon(Icons.arrow_upward, size: 18),
                          ),
                          IconButton(
                            key: ValueKey<String>(
                                'home-customize-down-${config.id.key}'),
                            tooltip: tr('home.customize.move_down'),
                            visualDensity: VisualDensity.compact,
                            onPressed: index == _layout.widgets.length - 1
                                ? null
                                : () => _move(config.id, 1),
                            icon: const Icon(Icons.arrow_downward, size: 18),
                          ),
                          DropdownButton<HomeWidgetSize>(
                            key: ValueKey<String>(
                                'home-customize-size-${config.id.key}'),
                            value: config.size,
                            isDense: true,
                            onChanged: (HomeWidgetSize? size) {
                              if (size != null) {
                                setState(() {
                                  _layout = _layout.withSize(config.id, size);
                                });
                              }
                            },
                            items: <DropdownMenuItem<HomeWidgetSize>>[
                              for (final HomeWidgetSize size
                                  in HomeWidgetSize.values)
                                DropdownMenuItem<HomeWidgetSize>(
                                  value: size,
                                  child: Text(tr(size.labelKey)),
                                ),
                            ],
                          ),
                          Switch(
                            key: ValueKey<String>(
                                'home-customize-visible-${config.id.key}'),
                            value: config.visible,
                            onChanged: (bool on) => setState(() {
                              _layout = _layout.withVisible(config.id, on);
                            }),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
