/// Share a shelf as a recommendation list for Tumblr or Discord.
///
/// The list has titles, authors, links and public tags. My ratings, reviews
/// and notes stay out until I tick them. I see the exact text before I copy it
/// or save it. Nothing is sent anywhere automatically.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/org/org_store.dart';
import '../../core/reviews/work_review.dart';
import '../../core/share/shelf_recommendation.dart';
import '../../theme/palettes.dart';
import '../downloads/folder_picker.dart';

class ShelfShareScreen extends StatefulWidget {
  const ShelfShareScreen({super.key, required this.shelf});

  final Shelf shelf;

  static Future<void> open(BuildContext context, Shelf shelf) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => ShelfShareScreen(shelf: shelf),
        ),
      );

  @override
  State<ShelfShareScreen> createState() => _ShelfShareScreenState();
}

class _ShelfShareScreenState extends State<ShelfShareScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _message;
  List<Work> _works = const <Work>[];
  Map<int, WorkReview> _reviews = const <int, WorkReview>{};
  List<ReviewCategory> _categories = const <ReviewCategory>[];
  RecommendationFormat _format = RecommendationFormat.markdown;
  ShelfRecommendationOptions _options = const ShelfRecommendationOptions();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final OrgStore store = OrgStore(scope.database, scope.workDao);
      final List<Work> works = widget.shelf.isSmart
          ? await store.worksForRules(widget.shelf.rules!)
          : await store.worksInShelf(widget.shelf.id);
      final Map<int, WorkReview> reviews =
          await ReviewStore(scope.settingsDao).all();
      final List<ReviewCategory> categories =
          await ReviewCategoryStore(scope.settingsDao).all();
      if (!mounted) {
        return;
      }
      setState(() {
        _works = works;
        _reviews = reviews;
        _categories = categories;
        _loading = false;
        _error = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = tr('share.shelf.screen.problem',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  String get _text => buildShelfRecommendation(
        shelf: widget.shelf,
        works: _works,
        format: _format,
        options: _options,
        reviews: _reviews,
        categories: _categories,
      );

  Future<void> _copy() async {
    if (_works.isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: _text));
    if (!mounted) {
      return;
    }
    setState(() => _message = tr('share.shelf.screen.copied'));
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(_message!)));
  }

  Future<void> _save() async {
    if (_busy || _works.isEmpty) {
      return;
    }
    final String? folder = await pickWritableFolder(
      context,
      title: tr('share.shelf.screen.where_file'),
      refusal:
          tr('screen.export.export.screen.that_folder_cannot_be_written_to'),
    );
    if (folder == null || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final String name =
          recommendationFileName(widget.shelf, _format, DateTime.now());
      final String path = '$folder${Platform.pathSeparator}$name';
      await File(path).writeAsString(_text, flush: true);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _message = tr('share.shelf.screen.saved', <String, String>{
          'value1': name,
          'value2': '${_works.length}',
        });
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = tr('screen.export.export.screen.the_file_could_not_be_written',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Scaffold(
      appBar: AppBar(title: Text(tr('share.shelf.screen.title'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _works.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: <Widget>[
                    Text(
                      tr('share.shelf.screen.save_hint'),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: palette.mutedText),
                    ),
                    const SizedBox(height: 16),
                    Text(tr('share.shelf.screen.format'),
                        style: theme.textTheme.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        ChoiceChip(
                          key: const ValueKey<String>(
                              'shelf-share-format-markdown'),
                          label: Text(tr('share.shelf.screen.markdown')),
                          selected: _format == RecommendationFormat.markdown,
                          onSelected: (bool _) => setState(
                              () => _format = RecommendationFormat.markdown),
                        ),
                        ChoiceChip(
                          key:
                              const ValueKey<String>('shelf-share-format-html'),
                          label: Text(tr('share.shelf.screen.html')),
                          selected: _format == RecommendationFormat.html,
                          onSelected: (bool _) => setState(
                              () => _format = RecommendationFormat.html),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(tr('share.shelf.screen.private_title'),
                        style: theme.textTheme.labelLarge),
                    const SizedBox(height: 4),
                    Text(
                      tr('share.shelf.screen.private_note'),
                      key: const ValueKey<String>('shelf-share-private-note'),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: palette.mutedText),
                    ),
                    CheckboxListTile(
                      key: const ValueKey<String>('shelf-share-ratings'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _options.includeRatings,
                      title: Text(tr('share.shelf.screen.include_ratings')),
                      onChanged: (bool? value) => setState(() => _options =
                          _options.copyWith(includeRatings: value ?? false)),
                    ),
                    CheckboxListTile(
                      key: const ValueKey<String>('shelf-share-reviews'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _options.includeReviews,
                      title: Text(tr('share.shelf.screen.include_reviews')),
                      onChanged: (bool? value) => setState(() => _options =
                          _options.copyWith(includeReviews: value ?? false)),
                    ),
                    CheckboxListTile(
                      key: const ValueKey<String>('shelf-share-notes'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _options.includeNotes,
                      title: Text(tr('share.shelf.screen.include_notes')),
                      onChanged: (bool? value) => setState(() => _options =
                          _options.copyWith(includeNotes: value ?? false)),
                    ),
                    const SizedBox(height: 12),
                    Text(tr('share.shelf.screen.preview'),
                        style: theme.textTheme.labelLarge),
                    const SizedBox(height: 6),
                    if (_works.isEmpty)
                      Text(
                        tr('share.shelf.screen.empty'),
                        key: const ValueKey<String>('shelf-share-empty'),
                        style: theme.textTheme.bodyMedium,
                      )
                    else
                      Container(
                        key: const ValueKey<String>('shelf-share-preview'),
                        width: double.infinity,
                        constraints: const BoxConstraints(minHeight: 140),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: palette.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: palette.border),
                        ),
                        child: SelectableText(
                          _text,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            color: palette.text,
                          ),
                        ),
                      ),
                    if (_message != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(_message!,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: palette.text)),
                    ],
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(_error!,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.error)),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton.icon(
                          key: const ValueKey<String>('shelf-share-copy'),
                          onPressed: _works.isEmpty ? null : _copy,
                          icon: const Icon(Icons.copy, size: 18),
                          label: Text(tr('share.shelf.screen.copy')),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey<String>('shelf-share-save'),
                          onPressed: (_works.isEmpty || _busy) ? null : _save,
                          icon: const Icon(Icons.save_alt, size: 18),
                          label: Text(tr('share.shelf.screen.save')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
    );
  }
}
