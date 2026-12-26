/// My review of one work: how I felt, whether I would read it again, what I
/// thought, and my stars and notes by category. Private: it stays on this
/// device and is never posted to AO3.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reviews/work_review.dart';
import '../../theme/palettes.dart';
import '../reviews/review_category_label.dart';
import '../tags/tag_actions.dart';
import '../../core/i18n/strings.dart';

class WorkReviewCard extends StatefulWidget {
  const WorkReviewCard({super.key, required this.work, this.onChanged});

  final Work work;

  /// Called after a save, so the page and the library can refresh.
  final VoidCallback? onChanged;

  @override
  State<WorkReviewCard> createState() => _WorkReviewCardState();
}

class _WorkReviewCardState extends State<WorkReviewCard> {
  ReviewStore? _store;
  ReviewCategoryStore? _categoryStore;
  WorkReview _review = const WorkReview();
  List<ReviewCategory> _categories = kBuiltInReviewCategories;
  final TextEditingController _liked = TextEditingController();
  final TextEditingController _notWorked = TextEditingController();
  final Map<String, TextEditingController> _categoryNotes =
      <String, TextEditingController>{};
  Timer? _debounce;
  bool _loading = true;
  bool _dirty = false;
  bool _categoriesOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      final AppScope scope = AppScope.of(context);
      _store = ReviewStore(scope.settingsDao);
      _categoryStore = ReviewCategoryStore(scope.settingsDao);
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_dirty) {
      _flush();
    }
    _liked.dispose();
    _notWorked.dispose();
    for (final TextEditingController controller in _categoryNotes.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Makes sure every category has a note box, and drops boxes for categories
  /// that are gone.
  void _syncNoteControllers() {
    final Set<String> ids = <String>{
      for (final ReviewCategory category in _categories) category.id,
    };
    for (final ReviewCategory category in _categories) {
      _categoryNotes.putIfAbsent(
        category.id,
        () => TextEditingController(text: _review.noteFor(category.id)),
      );
    }
    final List<String> stale = <String>[
      for (final String id in _categoryNotes.keys)
        if (!ids.contains(id)) id,
    ];
    for (final String id in stale) {
      _categoryNotes.remove(id)?.dispose();
    }
  }

  Future<void> _load() async {
    final ReviewStore? store = _store;
    final ReviewCategoryStore? categories = _categoryStore;
    final int? id = widget.work.id;
    if (store == null || categories == null) {
      return;
    }
    final List<ReviewCategory> list = await categories.all();
    final WorkReview? saved = id == null ? null : await store.forWork(id);
    if (!mounted) {
      return;
    }
    setState(() {
      _categories = list;
      _review = saved ?? const WorkReview();
      _liked.text = _review.liked;
      _notWorked.text = _review.notWorked;
      _syncNoteControllers();
      for (final MapEntry<String, TextEditingController> entry
          in _categoryNotes.entries) {
        entry.value.text = _review.noteFor(entry.key);
      }
      _loading = false;
    });
  }

  void _queueSave() {
    _dirty = true;
    _review = _review.copyWith(
      liked: _liked.text,
      notWorked: _notWorked.text,
      writtenAt: DateTime.now(),
    );
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), _flush);
  }

  Future<void> _flush() async {
    final ReviewStore? store = _store;
    final int? id = widget.work.id;
    _dirty = false;
    if (store != null && id != null) {
      await store.save(id, _review);
      if (!mounted) {
        return;
      }
      widget.onChanged?.call();
    }
  }

  Future<void> _setVerdict(ReviewVerdict? verdict) async {
    setState(() {
      _review = _review.copyWith(verdict: verdict, writtenAt: DateTime.now());
    });
    await _flush();
  }

  /// copyWith cannot clear an answer, so a tapped chip that is already on
  /// clears it by building the review again.
  Future<void> _setReadAgain(bool value) async {
    final bool? next = _review.readAgain == value ? null : value;
    setState(() {
      _review = WorkReview(
        verdict: _review.verdict,
        readAgain: next,
        liked: _liked.text,
        notWorked: _notWorked.text,
        writtenAt: DateTime.now(),
        ratings: _review.ratings,
        notes: _review.notes,
      );
    });
    await _flush();
  }

  Future<void> _setRating(int stars) async {
    final Work work = widget.work;
    if (work.id == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final int next = work.personalRating == stars ? 0 : stars;
    await scope.workDao.updateFields(
      work.id!,
      <String, Object?>{'personal_rating': next == 0 ? null : next},
    );
    if (!mounted) {
      return;
    }
    scope.libraryRevision.value++;
    widget.onChanged?.call();
  }

  /// Taps one star for a category. Tapping the same star again clears it.
  Future<void> _setCategoryRating(String categoryId, int stars) async {
    final int? current = _review.ratingFor(categoryId);
    setState(() {
      _review = _review
          .withCategoryRating(categoryId, current == stars ? null : stars)
          .copyWith(writtenAt: DateTime.now());
    });
    await _flush();
  }

  void _setCategoryNote(String categoryId, String text) {
    _review = _review
        .withCategoryNote(categoryId, text)
        .copyWith(writtenAt: DateTime.now());
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), _flush);
  }

  Future<void> _addCategory() async {
    final ReviewCategoryStore? store = _categoryStore;
    if (store == null) {
      return;
    }
    final String? name = await askText(
      context,
      tr('screen.work.work.review.card.add_category'),
      '',
    );
    if (name == null || name.trim().isEmpty) {
      return;
    }
    final ReviewCategory? added = await store.add(name);
    if (added == null || !mounted) {
      return;
    }
    setState(() {
      _categories = <ReviewCategory>[..._categories, added];
      _syncNoteControllers();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final TextStyle? hint =
        theme.textTheme.bodySmall?.copyWith(color: palette.mutedText);
    final int? rating = widget.work.personalRating;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(tr('screen.work.work.review.card.my_review'),
                  style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 4),
            Text(
              tr('screen.work.work.review.card.private_it_stays_on_this_device'),
              style: hint,
            ),
            const SizedBox(height: 12),
            Text(tr('screen.work.work.review.card.what_did_think'),
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final ReviewVerdict verdict in ReviewVerdict.values)
                  FilterChip(
                    key: ValueKey<String>('review-verdict-${verdict.name}'),
                    label: Text(verdict.label),
                    selected: _review.verdict == verdict,
                    onSelected: (bool on) => _setVerdict(on ? verdict : null),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  label: rating == null
                      ? tr('screen.work.work.review.card.my_rating_not_set')
                      : tr('screen.looking.rereads.screen.my_rating_value1_of',
                          <String, String>{'value1': '$rating'}),
                  child: ExcludeSemantics(
                    child: Text(tr('screen.bulk.bulk.bar.my_rating'),
                        style: theme.textTheme.titleSmall),
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    for (int star = 1; star <= 5; star++)
                      Semantics(
                        button: true,
                        label: tr('review.card.rate_value1_of_5',
                            <String, String>{'value1': '$star'}),
                        onTap: () => _setRating(star),
                        child: ExcludeSemantics(
                          child: IconButton(
                            key: ValueKey<String>('review-star-$star'),
                            tooltip: tr('review.card.rate_value1_of_5',
                                <String, String>{'value1': '$star'}),
                            onPressed: () => _setRating(star),
                            icon: Icon(
                              (rating ?? 0) >= star
                                  ? Icons.star
                                  : Icons.star_border,
                              color: palette.accent,
                            ),
                          ),
                        ),
                      ),
                    if (rating != null)
                      Semantics(
                        button: true,
                        label: tr('review.card.clear_rating'),
                        onTap: () => _setRating(rating),
                        child: ExcludeSemantics(
                          child: TextButton(
                            key: const ValueKey<String>('review-clear-rating'),
                            onPressed: () => _setRating(rating),
                            child: Text(tr('screen.bulk.bulk.bar.clear')),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: <Widget>[
                Text(
                  tr('screen.work.work.review.card.ratings_by_category'),
                  style: theme.textTheme.titleSmall,
                ),
                TextButton.icon(
                  key: const ValueKey<String>('review-categories-toggle'),
                  onPressed: () =>
                      setState(() => _categoriesOpen = !_categoriesOpen),
                  icon: Icon(
                    _categoriesOpen ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  label: Text(_categoriesOpen
                      ? tr('screen.work.work.review.card.hide_categories')
                      : tr('screen.work.work.review.card.show_categories')),
                ),
              ],
            ),
            if (_categoriesOpen) ...<Widget>[
              Text(
                tr('screen.work.work.review.card.category_ratings_are_private'),
                style: hint,
              ),
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  Text(
                    _review.ratings.isEmpty
                        ? tr('screen.work.work.review.card.not_rated')
                        : tr(
                            'screen.work.work.review.card.value1_categories_rated',
                            <String, String>{
                              'value1': '${_review.ratings.length}',
                            },
                          ),
                    style: hint,
                  ),
                  TextButton.icon(
                    key: const ValueKey<String>('review-add-category'),
                    onPressed: _addCategory,
                    icon: const Icon(Icons.add, size: 18),
                    label:
                        Text(tr('screen.work.work.review.card.add_category')),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final ReviewCategory category in _categories)
                _buildCategory(context, theme, palette, hint, category),
            ],
            const SizedBox(height: 4),
            Text(tr('screen.work.work.review.card.would_read_it_again'),
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                ChoiceChip(
                  key: const ValueKey<String>('review-read-again-yes'),
                  label: Text(tr('screen.work.work.review.card.yes')),
                  selected: _review.readAgain == true,
                  onSelected: (bool _) => _setReadAgain(true),
                ),
                ChoiceChip(
                  key: const ValueKey<String>('review-read-again-no'),
                  label: Text(tr('screen.work.work.review.card.no')),
                  selected: _review.readAgain == false,
                  onSelected: (bool _) => _setReadAgain(false),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('review-liked'),
              controller: _liked,
              minLines: 2,
              maxLines: 5,
              textInputAction: TextInputAction.newline,
              onChanged: (_) => _queueSave(),
              onTapOutside: (_) => _flush(),
              decoration: InputDecoration(
                labelText: tr('screen.work.work.review.card.what_liked'),
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('review-not-worked'),
              controller: _notWorked,
              minLines: 2,
              maxLines: 5,
              textInputAction: TextInputAction.newline,
              onChanged: (_) => _queueSave(),
              onTapOutside: (_) => _flush(),
              decoration: InputDecoration(
                labelText:
                    tr('screen.work.work.review.card.what_did_not_work_for_me'),
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            if (_loading) ...<Widget>[
              const SizedBox(height: 8),
              Text(tr('screen.work.work.review.card.reading_my_review'),
                  style: hint),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategory(
    BuildContext context,
    ThemeData theme,
    AppPalette palette,
    TextStyle? hint,
    ReviewCategory category,
  ) {
    final String label = reviewCategoryLabel(category);
    final int? stars = _review.ratingFor(category.id);
    final TextEditingController controller = _categoryNotes.putIfAbsent(
      category.id,
      () => TextEditingController(text: _review.noteFor(category.id)),
    );
    return Padding(
      key: ValueKey<String>('review-category-${category.id}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  label: stars == null
                      ? '$label, ${tr('screen.work.work.review.card.not_rated')}'
                      : '$label, ${tr('screen.looking.rereads.screen.value1_of', <String, String>{
                              'value1': '$stars'
                            })}',
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              for (int star = 1; star <= 5; star++)
                Semantics(
                  button: true,
                  label: tr('review.category.rate_value1_value2_of_5',
                      <String, String>{'value1': label, 'value2': '$star'}),
                  onTap: () => _setCategoryRating(category.id, star),
                  child: ExcludeSemantics(
                    child: IconButton(
                      key: ValueKey<String>(
                          'review-category-${category.id}-star-$star'),
                      tooltip: tr('review.category.rate_value1_value2_of_5',
                          <String, String>{'value1': label, 'value2': '$star'}),
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      onPressed: () => _setCategoryRating(category.id, star),
                      icon: Icon(
                        (stars ?? 0) >= star ? Icons.star : Icons.star_border,
                        color: palette.accent,
                        size: 22,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          TextField(
            key: ValueKey<String>('review-category-${category.id}-note'),
            controller: controller,
            maxLines: 2,
            minLines: 1,
            textInputAction: TextInputAction.newline,
            onChanged: (String value) => _setCategoryNote(category.id, value),
            onTapOutside: (_) => _flush(),
            decoration: InputDecoration(
              labelText: tr(
                'screen.work.work.review.card.note_for_value1',
                <String, String>{'value1': label},
              ),
              hintText: tr('screen.work.work.review.card.optional'),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}
