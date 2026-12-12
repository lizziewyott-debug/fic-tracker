/// The related fics card: inspirations, sequels, translations and podfics.
///
/// The AO3 page is read only when I press the button, one request at a time, at
/// least 5 seconds apart. Nothing here sends anything to AO3 or changes a fic.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/related_works.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/sync/sync_service.dart';
import '../../theme/palettes.dart';
import 'work_detail_screen.dart';

class RelatedWorksCard extends StatefulWidget {
  const RelatedWorksCard({super.key, required this.work, this.onOpenWork});

  final Work work;

  /// Called instead of opening the fic page, when the screen wants that.
  final void Function(int workId)? onOpenWork;

  @override
  State<RelatedWorksCard> createState() => _RelatedWorksCardState();
}

/// What the library says about one related fic.
class _Marker {
  const _Marker({required this.workId, required this.isRead});

  final int workId;
  final bool isRead;
}

class _RelatedWorksCardState extends State<RelatedWorksCard> {
  List<RelatedWork> _items = const <RelatedWork>[];
  Map<String, _Marker> _markers = <String, _Marker>{};
  bool _reading = false;
  bool _loaded = false;
  String? _problem;

  Future<void> _load() async {
    final String ao3Id = (widget.work.ao3Id ?? '').trim();
    final AppScope scope = AppScope.of(context);
    if (ao3Id.isEmpty) {
      setState(() => _problem = 'This fic has no AO3 page to read.');
      return;
    }
    final SyncService? sync = scope.syncService;
    if (sync == null) {
      setState(() => _problem = 'AO3 is not switched on in this build.');
      return;
    }
    setState(() {
      _reading = true;
      _problem = null;
    });
    try {
      final String html = await sync.readWorkPageHtml(ao3Id);
      final ParsedRelated parsed = parseRelatedWorks(html);
      final Map<String, _Marker> markers = <String, _Marker>{};
      for (final RelatedWork item in parsed.items) {
        final String? id = item.ao3Id;
        if (id == null) {
          continue;
        }
        final Work? mine = await scope.workDao.findByAo3Id(id);
        if (mine?.id != null) {
          markers[id] = _Marker(
            workId: mine!.id!,
            isRead: mine.readingStatus == ReadingStatus.read ||
                (mine.chaptersTotal != null &&
                    mine.currentChapter != null &&
                    mine.currentChapter! >= mine.chaptersTotal!),
          );
        }
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _items = parsed.items;
        _markers = markers;
        _reading = false;
        _loaded = true;
      });
    } on Ao3RateLimited {
      _fail('AO3 asked the app to wait. Try again in a few minutes.');
    } on Ao3NeedsSignIn {
      _fail(
          'AO3 needs you to sign in again. Open Settings, then AO3 and sync.');
    } on Ao3NotFound {
      _fail('AO3 does not show this fic any more.');
    } on Ao3NetworkError catch (error) {
      _fail('AO3 could not be reached: ${error.message}');
    } on Object catch (error) {
      _fail('The page could not be read: $error');
    }
  }

  void _fail(String message) {
    if (!mounted) {
      return;
    }
    setState(() {
      _reading = false;
      _problem = message;
    });
  }

  Future<void> _open(RelatedWork item) async {
    final String? ao3Id = item.ao3Id;
    if (ao3Id == null) {
      await _copy(item);
      return;
    }
    final _Marker? mine = _markers[ao3Id];
    if (mine != null) {
      final int workId = mine.workId;
      final void Function(int)? open = widget.onOpenWork;
      if (open != null) {
        open(workId);
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => WorkDetailScreen(workId: workId),
        ),
      );
      return;
    }
    await _copy(item);
  }

  Future<void> _copy(RelatedWork item) async {
    await Clipboard.setData(ClipboardData(text: item.url));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Link copied: ${item.url}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Card(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Related fics',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Inspirations, sequels, translations and podfics. Fic Tracker reads '
              'the work page only when you press the button, one request at a '
              'time, at least 5 seconds apart.',
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: <Widget>[
                FilledButton.tonalIcon(
                  key: const ValueKey<String>('find-related-fics'),
                  onPressed: _reading ? null : _load,
                  icon: _reading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.hub_outlined, size: 18),
                  label: Text(_reading
                      ? 'Reading the page…'
                      : _loaded
                          ? 'Read again'
                          : 'Find related fics'),
                ),
              ],
            ),
            if (_problem != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _problem!,
                key: const ValueKey<String>('related-problem'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            if (_loaded && _items.isEmpty && _problem == null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                'AO3 shows no related fics for this one.',
                key: const ValueKey<String>('related-empty'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
            ],
            if (_items.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  '${_items.length} related ${_items.length == 1 ? 'fic' : 'fics'}',
                  key: const ValueKey<String>('related-count'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: palette.mutedText),
                ),
              ),
              for (final RelatedWork item in _items)
                _Row(
                  item: item,
                  marker: item.ao3Id == null ? null : _markers[item.ao3Id],
                  onTap: () => _open(item),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.marker, required this.onTap});

  final RelatedWork item;
  final _Marker? marker;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final bool mine = marker != null;
    return ListTile(
      key: ValueKey<String>(
          'related-${item.kind.name}-${item.ao3Id ?? item.url}'),
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: Icon(
        switch (item.kind) {
          RelatedKind.inspiredBy => Icons.lightbulb_outline,
          RelatedKind.sequel => Icons.arrow_forward,
          RelatedKind.prequel => Icons.arrow_back,
          RelatedKind.translation => Icons.translate,
          RelatedKind.podfic => Icons.mic_none,
          RelatedKind.remix => Icons.shuffle,
          RelatedKind.other => Icons.link,
        },
        size: 20,
      ),
      title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        <String>[
          item.kind.label,
          if ((item.author ?? '').trim().isNotEmpty)
            'by ${item.author!.trim()}',
          if (mine) 'In your library',
          if (marker?.isRead ?? false) 'Read',
          if (!mine) 'Tap to copy the link',
        ].join(' · '),
        style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
      ),
      trailing: Icon(
        mine ? Icons.menu_book_outlined : Icons.content_copy,
        size: 18,
        color: palette.mutedText,
      ),
    );
  }
}
