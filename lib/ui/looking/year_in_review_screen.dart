/// My year in review: one page of numbers about the year, with a switch to
/// hide any part and a button that saves the page as a picture.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/looking/reread_store.dart';
import '../../core/looking/year_in_review.dart';
import '../../core/models/work.dart';

class YearInReviewScreen extends StatefulWidget {
  const YearInReviewScreen({super.key, this.year});

  final int? year;

  static Future<void> open(BuildContext context, {int? year}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => YearInReviewScreen(year: year),
      ),
    );
  }

  @override
  State<YearInReviewScreen> createState() => _YearInReviewScreenState();
}

class _YearInReviewScreenState extends State<YearInReviewScreen> {
  final GlobalKey _pictureKey = GlobalKey();
  List<Work> _works = const <Work>[];
  List<Reread> _rereads = const <Reread>[];
  final Set<String> _hidden = <String>{};
  int _year = DateTime.now().year;
  bool _loading = true;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    final List<Reread> rereads =
        await RereadStore.fromAppDatabase(scope.database).all();
    if (!mounted) {
      return;
    }
    setState(() {
      _works = works;
      _rereads = rereads;
      _year = widget.year ?? DateTime.now().year;
      _loading = false;
    });
  }

  List<int> get _years {
    final Set<int> years = <int>{DateTime.now().year};
    for (final Work work in _works) {
      if (work.dateFinished != null) {
        years.add(work.dateFinished!.year);
      }
    }
    for (final Reread reread in _rereads) {
      final DateTime? at = reread.finishedAt ?? reread.startedAt;
      if (at != null) {
        years.add(at.year);
      }
    }
    final List<int> sorted = years.toList()
      ..sort((int a, int b) => b.compareTo(a));
    return sorted;
  }

  Future<void> _savePicture(YearReview review) async {
    final AppScope scope = AppScope.of(context);
    final RenderRepaintBoundary? boundary = _pictureKey.currentContext
        ?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || _saving) {
      return;
    }
    setState(() => _saving = true);
    try {
      final ui.Image image = await boundary.toImage(pixelRatio: 3);
      final ByteData? bytes =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) {
        throw StateError('The picture could not be made.');
      }
      final Directory folder = Directory(scope.rootFolder);
      await folder.create(recursive: true);
      final String name = 'Fic Tracker year in review ${review.year}.png';
      final File file = File(p.join(folder.path, name));
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Picture saved in the app folder as $name')),
      );
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('The picture could not be saved: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final YearReview review = YearReview.compute(
      year: _year,
      works: _works,
      rereads: _rereads,
      hidden: _hidden,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Year in review')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: const ValueKey<String>('review-year'),
                            initialValue:
                                _years.contains(_year) ? _year : _years.first,
                            decoration: const InputDecoration(
                              labelText: 'Year',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: _years
                                .map(
                                  (int year) => DropdownMenuItem<int>(
                                    value: year,
                                    child: Text('$year'),
                                  ),
                                )
                                .toList(),
                            onChanged: (int? value) {
                              if (value != null) {
                                setState(() => _year = value);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          key: const ValueKey<String>('save-review-picture'),
                          onPressed:
                              _saving ? null : () => _savePicture(review),
                          icon: const Icon(Icons.image_outlined),
                          label:
                              Text(_saving ? 'Saving...' : 'Save as picture'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    RepaintBoundary(
                      key: _pictureKey,
                      child: Container(
                        color: theme.colorScheme.surface,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'My $_year in reading',
                              style: theme.textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Fic Tracker',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 16),
                            if (review.isEmpty)
                              Text(
                                'Nothing finished in this year.',
                                style: theme.textTheme.bodyLarge,
                              ),
                            if (review.shows(ReviewBlocks.finished) &&
                                review.worksFinished > 0)
                              _line(
                                theme,
                                'Works finished',
                                '${review.worksFinished}',
                              ),
                            if (review.shows(ReviewBlocks.words) &&
                                review.wordsRead > 0)
                              _line(
                                theme,
                                'Words read',
                                NumberFormat.decimalPattern().format(
                                  review.wordsRead,
                                ),
                              ),
                            if (review.shows(ReviewBlocks.longest) &&
                                review.longestTitle != null)
                              _line(
                                theme,
                                'Longest work',
                                '${review.longestTitle} '
                                    '(${NumberFormat.decimalPattern().format(review.longestWords)} words)',
                              ),
                            if (review.shows(ReviewBlocks.rereads) &&
                                review.rereads > 0)
                              _line(
                                theme,
                                'Rereads',
                                '${review.rereads}',
                              ),
                            if (review.shows(ReviewBlocks.month) &&
                                review.bestMonth != null)
                              _line(theme, 'Best month', review.bestMonth!),
                            if (review.shows(ReviewBlocks.fandoms) &&
                                review.fandoms.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 12),
                              Text(
                                'Top fandoms',
                                style: theme.textTheme.titleSmall,
                              ),
                              for (final ReviewCount count in review.fandoms)
                                Text(
                                  '${count.name} (${count.count})',
                                  style: theme.textTheme.bodyMedium,
                                ),
                            ],
                            if (review.shows(ReviewBlocks.ships) &&
                                review.ships.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 12),
                              Text(
                                'Top ships',
                                style: theme.textTheme.titleSmall,
                              ),
                              for (final ReviewCount count in review.ships)
                                Text(
                                  '${count.name} (${count.count})',
                                  style: theme.textTheme.bodyMedium,
                                ),
                            ],
                            if (review.shows(ReviewBlocks.authors) &&
                                review.authors.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 12),
                              Text(
                                'Top authors',
                                style: theme.textTheme.titleSmall,
                              ),
                              for (final ReviewCount count in review.authors)
                                Text(
                                  '${count.name} (${count.count})',
                                  style: theme.textTheme.bodyMedium,
                                ),
                            ],
                            const SizedBox(height: 16),
                            Text(
                              '${review.daysRead} days with reading.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'What to show',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Turn a part off to keep it out of the picture. This '
                      'changes only this page, never your library.',
                      style: theme.textTheme.bodySmall,
                    ),
                    for (final String block in ReviewBlocks.all)
                      SwitchListTile(
                        key: ValueKey<String>('review-block-$block'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(ReviewBlocks.label(block)),
                        value: !_hidden.contains(block),
                        onChanged: (bool shown) {
                          setState(() {
                            if (shown) {
                              _hidden.remove(block);
                            } else {
                              _hidden.add(block);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _line(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 150,
            child: Text(label, style: theme.textTheme.bodyMedium),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.titleSmall,
            ),
          ),
        ],
      ),
    );
  }
}
