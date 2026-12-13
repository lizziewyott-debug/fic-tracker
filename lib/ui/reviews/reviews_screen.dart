/// Every review I wrote, newest first, searchable and filtered by verdict.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reviews/work_review.dart';
import '../../theme/palettes.dart';
import '../common/status_chip.dart';
import '../work/work_detail_screen.dart';
import '../../core/i18n/strings.dart';

class ReviewsScreen extends StatefulWidget {
  const ReviewsScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
            builder: (BuildContext _) => const ReviewsScreen()),
      );

  @override
  State<ReviewsScreen> createState() => _ReviewsScreenState();
}

class _ReviewsScreenState extends State<ReviewsScreen> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  List<ReviewEntry> _entries = const <ReviewEntry>[];
  final Set<ReviewVerdict> _verdicts = <ReviewVerdict>{};
  String _needle = '';
  bool _loading = true;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _entries.isEmpty) {
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<Work> works = await scope.workDao.all();
      final ReviewStore store = ReviewStore(scope.settingsDao);
      final Map<int, WorkReview> reviews = await store.all();
      if (!mounted) {
        return;
      }
      setState(() {
        _entries = reviewEntries(works, reviews);
        _loading = false;
        _error = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = tr(
            'screen.reviews.reviews.screen.your_reviews_could_not_be_read',
            <String, String>{'value1': '$error'});
      });
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) {
        setState(() => _needle = value);
      }
    });
  }

  Future<void> _openWork(ReviewEntry entry) async {
    final int? id = entry.workId;
    if (id == null) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => WorkDetailScreen(workId: id),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final List<ReviewEntry> shown = filterReviews(
      _entries,
      search: _needle,
      verdicts: _verdicts,
    );

    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.organize.reviews'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          Text(
            tr('screen.reviews.reviews.screen.private_reviews_of_the_fics_you'),
            style:
                theme.textTheme.bodyMedium?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey<String>('reviews-search'),
            controller: _search,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: tr('screen.reviews.reviews.screen.search_my_reviews'),
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final ReviewVerdict verdict in ReviewVerdict.values)
                FilterChip(
                  key: ValueKey<String>('reviews-filter-${verdict.name}'),
                  label: Text(verdict.label),
                  selected: _verdicts.contains(verdict),
                  onSelected: (bool on) => setState(() {
                    if (on) {
                      _verdicts.add(verdict);
                    } else {
                      _verdicts.remove(verdict);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              _loading
                  ? tr('screen.reviews.reviews.screen.reading_your_reviews')
                  : tr(
                      'screen.reviews.reviews.screen.value1_of_value2_reviews',
                      <String, String>{
                          'value1': '${shown.length}',
                          'value2': '${_entries.length}'
                        }),
              key: const ValueKey<String>('reviews-count'),
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Text(_error!,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.error))
          else if (_loading)
            LinearProgressIndicator(
              semanticsLabel:
                  tr('screen.reviews.reviews.screen.reading_your_reviews_7'),
            )
          else if (_entries.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: EmptyState(
                icon: Icons.rate_review_outlined,
                title: tr('screen.reviews.reviews.screen.no_reviews_yet'),
                message: tr(
                    'screen.reviews.reviews.screen.open_fic_then_write_in_my'),
              ),
            )
          else if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: EmptyState(
                icon: Icons.search_off,
                title: tr('screen.reviews.reviews.screen.no_review_matches'),
                message: tr(
                    'screen.reviews.reviews.screen.clear_the_search_or_the_verdict'),
              ),
            )
          else
            for (final ReviewEntry entry in shown)
              _ReviewTile(entry: entry, onTap: () => _openWork(entry)),
        ],
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.entry, required this.onTap});

  final ReviewEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final WorkReview review = entry.review;
    final int? rating = entry.work.personalRating;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                entry.work.title,
                style: theme.textTheme.titleSmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                entry.work.authorLine,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (review.verdict != null)
                    StatusChip(
                      label: review.verdict!.label,
                      color: palette.accent,
                      icon: Icons.rate_review_outlined,
                    ),
                  if (rating != null)
                    StatusChip(
                      label: tr('screen.looking.rereads.screen.value1_of',
                          <String, String>{'value1': '$rating'}),
                      color: palette.accent,
                      icon: Icons.star_outline,
                    ),
                  if (review.writtenAt != null)
                    Text(
                      DateFormat.yMMMd().format(review.writtenAt!),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: palette.mutedText),
                    ),
                ],
              ),
              if (review.firstLine.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  review.firstLine,
                  style: theme.textTheme.bodyMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
