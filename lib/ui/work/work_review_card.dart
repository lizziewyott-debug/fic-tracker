/// My review of one work: how I felt, whether I would read it again, and what
/// I thought. Private: it stays on this device and is never posted to AO3.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reviews/work_review.dart';
import '../../theme/palettes.dart';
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
  WorkReview _review = const WorkReview();
  final TextEditingController _liked = TextEditingController();
  final TextEditingController _notWorked = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  bool _dirty = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = ReviewStore(AppScope.of(context).settingsDao);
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
    super.dispose();
  }

  Future<void> _load() async {
    final ReviewStore? store = _store;
    final int? id = widget.work.id;
    if (store == null || id == null) {
      setState(() => _loading = false);
      return;
    }
    final WorkReview? saved = await store.forWork(id);
    if (!mounted) {
      return;
    }
    setState(() {
      _review = saved ?? const WorkReview();
      _liked.text = _review.liked;
      _notWorked.text = _review.notWorked;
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
    scope.libraryRevision.value++;
    widget.onChanged?.call();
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
            Semantics(
              label: rating == null
                  ? tr('screen.work.work.review.card.my_rating_not_set')
                  : tr('screen.looking.rereads.screen.my_rating_value1_of',
                      <String, String>{'value1': '$rating'}),
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(tr('screen.bulk.bulk.bar.my_rating'),
                        style: theme.textTheme.titleSmall),
                    Row(
                      children: <Widget>[
                        for (int star = 1; star <= 5; star++)
                          IconButton(
                            key: ValueKey<String>('review-star-$star'),
                            tooltip: tr(
                                'screen.looking.rereads.screen.value1_of',
                                <String, String>{'value1': '$star'}),
                            onPressed: () => _setRating(star),
                            icon: Icon(
                              (rating ?? 0) >= star
                                  ? Icons.star
                                  : Icons.star_border,
                              color: palette.accent,
                            ),
                          ),
                        if (rating != null)
                          TextButton(
                            key: const ValueKey<String>('review-clear-rating'),
                            onPressed: () => _setRating(rating),
                            child: Text(tr('screen.bulk.bulk.bar.clear')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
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
}
