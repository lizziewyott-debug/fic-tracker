/// Tag cleanup suggestions: bookmark tags that look like the same tag written
/// in different ways, or with a small typo.
///
/// Suggestions are never merged automatically. I pick the spelling to keep and
/// press a preview button; the preview screen then follows all tag edit rules,
/// including the explicit "Save to AO3" and "Apply in the app only" choices.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/tags/tag_batch_service.dart';
import '../../core/tags/tag_batch_store.dart';
import '../../core/tags/tag_workshop.dart';
import 'tag_rename_screen.dart';

class TagCleanupScreen extends StatefulWidget {
  const TagCleanupScreen({
    super.key,
    this.minGap = kTagBatchMinGap,
    this.wait,
  });

  final Duration minGap;
  final TagBatchWait? wait;

  @override
  State<TagCleanupScreen> createState() => _TagCleanupScreenState();
}

class _TagCleanupScreenState extends State<TagCleanupScreen> {
  List<TagCleanupSuggestion> _suggestions = const <TagCleanupSuggestion>[];
  Map<int, String> _targets = <int, String>{};
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<Work> works = await scope.workDao.all();
      final List<String> extra =
          await TagPresetStore.fromAppDatabase(scope.database).allTags();
      final List<TagUsage> usage =
          collectTagUsageSpellings(works, extraNames: extra);
      final List<TagCleanupSuggestion> suggestions =
          findTagCleanupSuggestions(usage);
      if (!mounted) {
        return;
      }
      setState(() {
        _suggestions = suggestions;
        _targets = <int, String>{
          for (int i = 0; i < suggestions.length; i++)
            i: suggestions[i].suggestedTarget,
        };
        _loading = false;
        _problem = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _problem = describeProblem(error).message;
      });
    }
  }

  Future<void> _preview(int index, TagCleanupSuggestion suggestion) async {
    final String target = _targets[index] ?? suggestion.suggestedTarget;
    final List<String> sources = suggestion.names
        .where((String name) => cleanTagName(name) != cleanTagName(target))
        .toList(growable: false);
    if (sources.isEmpty) {
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (BuildContext _) => TagRenameScreen(
        initialSources: sources,
        initialTarget: target,
        heading: tr('tag.cleanup.preview_title'),
        minGap: widget.minGap,
        wait: widget.wait,
      ),
    ));
    if (mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('tag.cleanup.title'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                            tr('tag.tools.problem',
                                <String, String>{'value1': _problem!}),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(tr('common.tryAgain')),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: <Widget>[
                    Text(
                      tr('tag.cleanup.intro'),
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    if (_suggestions.isEmpty)
                      Text(
                        tr('tag.cleanup.none'),
                        key: const ValueKey<String>('tag-cleanup-none'),
                        style: theme.textTheme.bodyMedium,
                      )
                    else
                      for (int i = 0; i < _suggestions.length; i++)
                        Card(
                          key: ValueKey<String>('tag-cleanup-suggestion-$i'),
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  _suggestions[i].isTypo
                                      ? tr('tag.cleanup.reason.typo')
                                      : tr('tag.cleanup.reason.layout'),
                                  style: theme.textTheme.labelLarge,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  <String>[
                                    for (final String name
                                        in _suggestions[i].names)
                                      '$name (${_suggestions[i].counts[name] ?? 0})',
                                  ].join(' · '),
                                  style: theme.textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 10),
                                DropdownButtonFormField<String>(
                                  key:
                                      ValueKey<String>('tag-cleanup-target-$i'),
                                  initialValue: _targets[i] ??
                                      _suggestions[i].suggestedTarget,
                                  decoration: InputDecoration(
                                    labelText: tr('tag.cleanup.keep_label'),
                                    border: const OutlineInputBorder(),
                                  ),
                                  items: <DropdownMenuItem<String>>[
                                    for (final String name
                                        in _suggestions[i].names)
                                      DropdownMenuItem<String>(
                                        value: name,
                                        child: Text(name),
                                      ),
                                  ],
                                  onChanged: (String? value) {
                                    if (value != null) {
                                      setState(() => _targets[i] = value);
                                    }
                                  },
                                ),
                                const SizedBox(height: 10),
                                FilledButton.icon(
                                  key: ValueKey<String>(
                                      'tag-cleanup-preview-$i'),
                                  onPressed: () => _preview(i, _suggestions[i]),
                                  icon: const Icon(Icons.visibility_outlined),
                                  label: Text(tr('tag.cleanup.preview')),
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
    );
  }
}
