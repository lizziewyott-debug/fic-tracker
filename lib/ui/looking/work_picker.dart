/// A small picker for one work: tap a work to choose it. Used by the reread
/// screen and the rec card.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/i18n/strings.dart';

/// Shows the works in a searchable list and returns the one I tap, or null.
Future<Work?> pickWork(
  BuildContext context, {
  String? title,
}) {
  return showDialog<Work>(
    context: context,
    builder: (BuildContext dialogContext) => _WorkPickerDialog(
        title: title ?? tr('screen.looking.rec.card.screen.choose_fic')),
  );
}

class _WorkPickerDialog extends StatefulWidget {
  const _WorkPickerDialog({required this.title});

  final String title;

  @override
  State<_WorkPickerDialog> createState() => _WorkPickerDialogState();
}

class _WorkPickerDialogState extends State<_WorkPickerDialog> {
  List<Work> _all = const <Work>[];
  String _search = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    if (!mounted) {
      return;
    }
    setState(() {
      _all = works;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final String needle = _search.trim().toLowerCase();
    final List<Work> shown = needle.isEmpty
        ? _all
        : _all
            .where((Work work) =>
                work.title.toLowerCase().contains(needle) ||
                work.authorLine.toLowerCase().contains(needle))
            .toList();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          children: <Widget>[
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                labelText:
                    tr('screen.looking.work.picker.search_by_title_or_author'),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (String value) => setState(() => _search = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : shown.isEmpty
                      ? Center(
                          child: Text(
                              tr('screen.looking.work.picker.no_fic_matches')))
                      : ListView.builder(
                          itemCount: shown.length,
                          itemBuilder: (BuildContext context, int index) {
                            final Work work = shown[index];
                            return ListTile(
                              dense: true,
                              title: Text(work.title),
                              subtitle: Text(work.authorLine),
                              onTap: () => Navigator.of(context).pop(work),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
      ],
    );
  }
}
