/// Editing one work: my reading data, my notes, my bookmark tags.
///
/// The rules that shape this screen:
/// - AO3's own work tags are never touched here. Only bookmark tags and my own
///   labels can change, and every AO3 tag keeps its place in the order.
/// - Nothing is sent to AO3. This only writes to the local library.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/models/enums.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/sync/status_choice_store.dart';
import '../../theme/palettes.dart';
import '../common/status_chip.dart';
import 'work_format.dart';
import '../../core/i18n/strings.dart';

class WorkEditScreen extends StatefulWidget {
  const WorkEditScreen({super.key, required this.work});

  final Work work;

  /// Opens the editor and returns true when the work was saved.
  static Future<bool?> open(BuildContext context, Work work) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => WorkEditScreen(work: work),
      ),
    );
  }

  @override
  State<WorkEditScreen> createState() => _WorkEditScreenState();
}

class _WorkEditScreenState extends State<WorkEditScreen> {
  static final String _notSet = tr('screen.work.work.edit.screen.not_set');

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _title;
  late final TextEditingController _summary;
  late final TextEditingController _language;
  late final TextEditingController _words;
  late final TextEditingController _chaptersPosted;
  late final TextEditingController _chaptersTotal;
  late final TextEditingController _seriesName;
  late final TextEditingController _seriesPosition;
  late final TextEditingController _currentChapter;
  late final TextEditingController _timesRead;
  late final TextEditingController _notes;
  late final TextEditingController _dropReason;
  late final TextEditingController _droppedAt;
  late final TextEditingController _recommendedBy;

  late String _rating;
  late WorkStatus _workStatus;
  late ReadingStatus _readingStatus;
  late bool _favorite;
  int? _personalRating;
  late Priority _priority;
  DateTime? _dateStarted;
  DateTime? _dateFinished;
  late List<String> _bookmarkTags;
  late List<String> _labels;

  /// The fields I corrected by hand. A sync leaves these alone.
  late Set<String> _overrides;

  /// AO3's tags, kept aside untouched so their order and spelling never change.
  late final List<Tag> _ao3Tags;

  List<String> _bookmarkSuggestions = const <String>[];
  List<String> _labelSuggestions = const <String>[];

  bool _dirty = false;
  bool _saving = false;
  bool _loadedSuggestions = false;

  @override
  void initState() {
    super.initState();
    final Work work = widget.work;
    _title = _controller(work.title);
    _summary = _controller(work.summary ?? '');
    _language = _controller(work.language ?? '');
    _words = _controller(work.wordCount == null ? '' : '${work.wordCount}');
    _chaptersPosted = _controller(
        work.chaptersPosted == null ? '' : '${work.chaptersPosted}');
    _chaptersTotal =
        _controller(work.chaptersTotal == null ? '' : '${work.chaptersTotal}');
    _seriesName = _controller(work.seriesName ?? '');
    _seriesPosition = _controller(
        work.seriesPosition == null ? '' : '${work.seriesPosition}');
    _currentChapter = _controller(
        work.currentChapter == null ? '' : '${work.currentChapter}');
    _timesRead = _controller('${work.timesRead}');
    _notes = _controller(work.notes ?? '');
    _dropReason = _controller(work.dropReason ?? '');
    _droppedAt = _controller(work.droppedAtChapter ?? '');
    _recommendedBy = _controller(work.recommendedBy ?? '');

    _rating = (work.rating == null || work.rating!.trim().isEmpty)
        ? _notSet
        : work.rating!;
    _workStatus = work.workStatus;
    _readingStatus = work.readingStatus;
    _favorite = work.isFavorite;
    _personalRating = work.personalRating;
    _priority = work.priority;
    _dateStarted = work.dateStarted;
    _dateFinished = work.dateFinished;
    _bookmarkTags = work.bookmarkTags.map((Tag t) => t.name).toList();
    _labels = work.customLabels.map((Tag t) => t.name).toList();
    _overrides = <String>{...work.localOverrides};
    _ao3Tags = work.tags
        .where((Tag t) => t.kind.isWorkTag)
        .map((Tag t) => Tag(name: t.name, kind: t.kind, position: t.position))
        .toList();
  }

  TextEditingController _controller(String text) {
    final TextEditingController controller = TextEditingController(text: text);
    controller.addListener(_markDirty);
    return controller;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedSuggestions) {
      return;
    }
    _loadedSuggestions = true;
    _loadSuggestions();
  }

  Future<void> _loadSuggestions() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<String> bookmarkTags =
          await scope.workDao.tagNames(kind: TagKind.bookmark, limit: 60);
      final List<String> labels =
          await scope.workDao.tagNames(kind: TagKind.customLabel, limit: 60);
      if (!mounted) {
        return;
      }
      setState(() {
        _bookmarkSuggestions = bookmarkTags;
        _labelSuggestions = labels;
      });
    } on Object {
      // Suggestions are a convenience; the editor works without them.
    }
  }

  @override
  void dispose() {
    for (final TextEditingController controller in <TextEditingController>[
      _title,
      _summary,
      _language,
      _words,
      _chaptersPosted,
      _chaptersTotal,
      _seriesName,
      _seriesPosition,
      _currentChapter,
      _timesRead,
      _notes,
      _dropReason,
      _droppedAt,
      _recommendedBy,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty && mounted) {
      setState(() => _dirty = true);
    }
  }

  void _touch() => _markDirty();

  int? _asInt(TextEditingController controller) {
    final String text = controller.text.trim();
    return text.isEmpty ? null : int.tryParse(text);
  }

  String? _asText(TextEditingController controller) {
    final String text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  /// Builds the saved work. Fields the user does not own are copied as they are.
  Work _compose() {
    final List<Tag> tags = <Tag>[];
    int nextPosition = 0;
    for (final Tag tag in _ao3Tags) {
      tags.add(Tag(name: tag.name, kind: tag.kind, position: tag.position));
      if (tag.position >= nextPosition) {
        nextPosition = tag.position + 1;
      }
    }
    for (final String name in _bookmarkTags) {
      tags.add(Tag(name: name, kind: TagKind.bookmark, position: nextPosition));
      nextPosition++;
    }
    for (final String name in _labels) {
      tags.add(
          Tag(name: name, kind: TagKind.customLabel, position: nextPosition));
      nextPosition++;
    }

    // Every field I changed on this screen is remembered, so a later sync
    // never puts AO3's value back over my own.
    final Set<String> overrides = <String>{..._overrides};
    void note(String field, Object? mine, Object? fromAo3) {
      if (mine != fromAo3) {
        overrides.add(field);
      }
    }

    final String? rating = _rating == _notSet ? null : _rating;
    note('title', _title.text.trim(), widget.work.title);
    note('summary', _asText(_summary), widget.work.summary);
    note('rating', rating, widget.work.rating);
    note('language', _asText(_language), widget.work.language);
    note('word_count', _asInt(_words), widget.work.wordCount);
    note(
        'chapters_posted', _asInt(_chaptersPosted), widget.work.chaptersPosted);
    note('chapters_total', _asInt(_chaptersTotal), widget.work.chaptersTotal);
    note('work_status', _workStatus, widget.work.workStatus);
    note('series_name', _asText(_seriesName), widget.work.seriesName);
    note(
        'series_position', _asInt(_seriesPosition), widget.work.seriesPosition);

    return Work(
      id: widget.work.id,
      ao3Id: widget.work.ao3Id,
      title: _title.text.trim(),
      summary: _asText(_summary),
      workUrl: widget.work.workUrl,
      rating: _rating == _notSet ? null : _rating,
      language: _asText(_language),
      wordCount: _asInt(_words),
      chaptersPosted: _asInt(_chaptersPosted),
      chaptersTotal: _asInt(_chaptersTotal),
      workStatus: _workStatus,
      lastUpdated: widget.work.lastUpdated,
      isExternal: widget.work.isExternal,
      isDeletedOnAo3: widget.work.isDeletedOnAo3,
      isHidden: widget.work.isHidden,
      seriesName: _asText(_seriesName),
      seriesUrl: widget.work.seriesUrl,
      seriesPosition: _asInt(_seriesPosition),
      localOverrides: overrides,
      readingStatus: _readingStatus,
      isFavorite: _favorite,
      currentChapter: _asInt(_currentChapter),
      personalRating: _personalRating,
      dateStarted: _dateStarted,
      dateFinished: _dateFinished,
      timesRead: _asInt(_timesRead) ?? 0,
      notes: _asText(_notes),
      dropReason: _asText(_dropReason),
      droppedAtChapter: _asText(_droppedAt),
      priority: _priority,
      recommendedBy: _asText(_recommendedBy),
      isDownloaded: widget.work.isDownloaded,
      downloadFormat: widget.work.downloadFormat,
      downloadedAt: widget.work.downloadedAt,
      filePath: widget.work.filePath,
      createdAt: widget.work.createdAt,
      updatedAt: widget.work.updatedAt,
      lastSyncedAt: widget.work.lastSyncedAt,
      // Bookmark facts this screen does not edit. They must survive a save, or
      // a corrected title would quietly lose my collections and my
      // "Marked for later" mark.
      bookmarkId: widget.work.bookmarkId,
      bookmarkPrivate: widget.work.bookmarkPrivate,
      bookmarkRec: widget.work.bookmarkRec,
      bookmarkCollections: widget.work.bookmarkCollections,
      isMarkedForLater: widget.work.isMarkedForLater,
      ao3SeriesId: widget.work.ao3SeriesId,
      hiddenAt: widget.work.hiddenAt,
      ao3FetchedAt: widget.work.ao3FetchedAt,
      authors: widget.work.authors,
      tags: tags,
    );
  }

  Future<void> _save() async {
    final FormState? form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await scope.workDao.update(_compose());
      final int? id = widget.work.id;
      if (id != null && _readingStatus != widget.work.readingStatus) {
        await rememberManualChoice(scope.settingsDao, <int>[id]);
      }
      _dirty = false;
      messenger.showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.work.work.edit.screen.saved_in_your_library_on_this'))),
      );
      if (mounted) {
        navigator.pop(true);
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.work.work.edit.screen.the_changes_were_not_saved_value1',
                <String, String>{'value1': describeProblem(error).message}))),
      );
    }
  }

  Future<bool> _confirmDiscard() async {
    final bool? answer = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.work.work.edit.screen.discard_your_changes')),
        content: Text(
          tr('screen.work.work.edit.screen.the_fields_you_changed_on_this'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.work.work.edit.screen.keep_editing')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.work.work.edit.screen.discard_changes')),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  Future<void> _discard() async {
    if (!_dirty) {
      Navigator.of(context).pop(false);
      return;
    }
    final bool discard = await _confirmDiscard();
    if (!discard || !mounted) {
      return;
    }
    _dirty = false;
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final PaletteHolder holder = PaletteHolder.of(context);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          return;
        }
        final NavigatorState navigator = Navigator.of(context);
        final bool discard = await _confirmDiscard();
        if (discard && mounted) {
          _dirty = false;
          navigator.pop(false);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('screen.work.work.edit.screen.edit_fic')),
          actions: <Widget>[
            TextButton(
              onPressed: _dirty && !_saving ? _discard : null,
              child: Text(tr('screen.work.work.edit.screen.discard')),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(tr('common.save')),
              ),
            ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              _EditSection(
                title: tr('screen.work.work.detail.screen.the_fic'),
                subtitle: tr(
                    'screen.work.work.edit.screen.what_ao3_says_about_this_fic'),
                children: <Widget>[
                  _textField(
                    controller: _title,
                    label: tr('screen.work.work.edit.screen.title'),
                    validator: (String? value) {
                      if (value == null || value.trim().isEmpty) {
                        return tr(
                            'screen.work.work.edit.screen.title_is_needed');
                      }
                      return null;
                    },
                  ),
                  _textField(
                    controller: _summary,
                    label: tr('screen.work.work.edit.screen.summary'),
                    maxLines: 4,
                  ),
                  _dropdown<String>(
                    label: tr('screen.work.work.edit.screen.ao3_rating'),
                    value: _rating,
                    items: <String>[_notSet, ...kAo3Ratings],
                    labelFor: (String value) => value,
                    onChanged: (String? value) {
                      if (value == null) {
                        return;
                      }
                      setState(() => _rating = value);
                      _touch();
                    },
                  ),
                  _textField(
                    controller: _language,
                    label: tr('language.title'),
                    helper:
                        tr('screen.work.work.edit.screen.for_example_english'),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: _textField(
                          controller: _words,
                          label: tr('screen.browse.tag.page.screen.words'),
                          digits: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _textField(
                          controller: _chaptersPosted,
                          label: tr(
                              'screen.work.work.edit.screen.chapters_posted'),
                          digits: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _textField(
                          controller: _chaptersTotal,
                          label:
                              tr('screen.work.work.edit.screen.chapters_total'),
                          digits: true,
                          helper: '0 when unknown',
                          validator: _validateTotalChapters,
                        ),
                      ),
                    ],
                  ),
                  _dropdown<WorkStatus>(
                    label: tr('screen.work.work.detail.screen.fic_status'),
                    value: _workStatus,
                    items: WorkStatus.values,
                    labelFor: (WorkStatus value) => value.label,
                    onChanged: (WorkStatus? value) {
                      if (value == null) {
                        return;
                      }
                      setState(() => _workStatus = value);
                      _touch();
                    },
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        flex: 3,
                        child: _textField(
                          controller: _seriesName,
                          label: tr('settings.organize.series'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _textField(
                          controller: _seriesPosition,
                          label: tr('screen.work.work.edit.screen.part'),
                          digits: true,
                        ),
                      ),
                    ],
                  ),
                  if (_overrides.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _saving ? null : _useAo3Values,
                        icon: const Icon(Icons.restart_alt, size: 18),
                        label: Text(tr(
                            'screen.work.work.edit.screen.use_ao3_values_again')),
                      ),
                    ),
                ],
              ),
              _EditSection(
                title: tr('screen.work.work.detail.screen.my_reading'),
                subtitle: tr(
                    'screen.work.work.edit.screen.only_you_see_this_it_stays'),
                children: <Widget>[
                  _dropdown<ReadingStatus>(
                    label: tr('screen.bulk.bulk.bar.reading_status'),
                    value: _readingStatus,
                    items: ReadingStatus.values,
                    labelFor: (ReadingStatus value) => value.label,
                    onChanged: (ReadingStatus? value) {
                      if (value == null) {
                        return;
                      }
                      setState(() => _readingStatus = value);
                      _touch();
                    },
                    prefix: StatusChip.readingStatus(context, _readingStatus),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: _textField(
                          controller: _currentChapter,
                          label: tr(
                              'screen.work.work.edit.screen.current_chapter'),
                          digits: true,
                          validator: _validateCurrentChapter,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _textField(
                          controller: _timesRead,
                          label:
                              tr('screen.work.work.detail.screen.times_read'),
                          digits: true,
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _favorite,
                    title: Text(tr('screen.bulk.bulk.bar.favourite')),
                    onChanged: (bool value) {
                      setState(() => _favorite = value);
                      _touch();
                    },
                  ),
                  const SizedBox(height: 4),
                  Text(tr('screen.bulk.bulk.bar.my_rating'),
                      style: Theme.of(context).textTheme.bodySmall),
                  _StarRating(
                    value: _personalRating,
                    onChanged: (int? value) {
                      setState(() => _personalRating = value);
                      _touch();
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _DateField(
                          label: tr('screen.bulk.bulk.bar.date_started'),
                          value: _dateStarted,
                          onChanged: (DateTime? value) {
                            setState(() => _dateStarted = value);
                            _touch();
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _DateField(
                          label: tr('screen.bulk.bulk.bar.date_finished'),
                          value: _dateFinished,
                          onChanged: (DateTime? value) {
                            setState(() => _dateFinished = value);
                            _touch();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _dropdown<Priority>(
                    label: tr('screen.bulk.bulk.bar.tbr_priority'),
                    value: _priority,
                    items: Priority.values,
                    labelFor: (Priority value) => value.label,
                    onChanged: (Priority? value) {
                      if (value == null) {
                        return;
                      }
                      setState(() => _priority = value);
                      _touch();
                    },
                  ),
                  _textField(
                    controller: _recommendedBy,
                    label: tr('screen.work.work.detail.screen.recommended_by'),
                  ),
                  if (_readingStatus == ReadingStatus.dropped) ...<Widget>[
                    const SizedBox(height: 8),
                    _textField(
                      controller: _dropReason,
                      label: tr('screen.work.work.detail.screen.why_stopped'),
                      maxLines: 2,
                    ),
                    _textField(
                      controller: _droppedAt,
                      label: tr('screen.work.work.detail.screen.where_stopped'),
                      helper: tr(
                          'screen.work.work.detail.screen.for_example_chapter_12'),
                    ),
                  ],
                ],
              ),
              _EditSection(
                title: tr('screen.work.work.edit.screen.my_tags'),
                subtitle: tr(
                    'screen.work.work.edit.screen.only_my_bookmark_tags_and_labels'),
                children: <Widget>[
                  if (_ao3Tags.isNotEmpty) ...<Widget>[
                    Text(tr('screen.work.work.edit.screen.ao3_tags_read_only'),
                        style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _ao3Tags
                          .map((Tag tag) => TagPill(label: tag.name))
                          .toList(),
                    ),
                    const SizedBox(height: 14),
                  ],
                  TagEditor(
                    title:
                        tr('screen.reader.reader.details.panel.bookmark_tags'),
                    hint: tr(
                        'screen.tags.bookmark.tag.edit.screen.add_bookmark_tag'),
                    values: _bookmarkTags,
                    suggestions: _bookmarkSuggestions,
                    onAdd: (String value) => _addTag(value, isBookmark: true),
                    onRemove: (String value) {
                      setState(() => _bookmarkTags.remove(value));
                      _touch();
                    },
                  ),
                  const SizedBox(height: 14),
                  TagEditor(
                    title: tr('screen.reader.reader.details.panel.my_labels'),
                    hint: tr('screen.work.work.edit.screen.add_label'),
                    values: _labels,
                    suggestions: _labelSuggestions,
                    onAdd: (String value) => _addTag(value, isBookmark: false),
                    onRemove: (String value) {
                      setState(() => _labels.remove(value));
                      _touch();
                    },
                  ),
                ],
              ),
              _EditSection(
                title: tr('help.notes.topic'),
                children: <Widget>[
                  _textField(
                    controller: _notes,
                    label: tr('screen.work.work.edit.screen.my_notes'),
                    maxLines: 6,
                  ),
                ],
              ),
              Text(
                tr('screen.work.work.edit.screen.nothing_on_this_screen_is_sent'),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: holder.palette.mutedText),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Forgets my corrections, so the next sync takes AO3's values again.
  void _useAo3Values() {
    setState(() => _overrides.clear());
    _touch();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('screen.work.work.edit.screen.the_next_sync_will_use_ao3'),
        ),
      ),
    );
  }

  void _addTag(String raw, {required bool isBookmark}) {
    final String value = raw.trim();
    if (value.isEmpty) {
      return;
    }
    final List<String> target = isBookmark ? _bookmarkTags : _labels;
    final bool exists =
        target.any((String name) => name.toLowerCase() == value.toLowerCase());
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.work.work.edit.screen.value1_is_already_on_this_fic',
                <String, String>{'value1': value}))),
      );
      return;
    }
    setState(() => target.add(value));
    _touch();
  }

  String? _validateCurrentChapter(String? value) {
    final String text = (value ?? '').trim();
    if (text.isEmpty) {
      return null;
    }
    final int? chapter = int.tryParse(text);
    if (chapter == null) {
      return tr('screen.work.work.edit.screen.use_digits_only');
    }
    final int? posted = int.tryParse(_chaptersPosted.text.trim());
    if (posted != null && chapter > posted) {
      return tr(
          'screen.work.work.edit.screen.not_more_than_chapters_posted_value1',
          <String, String>{'value1': '$posted'});
    }
    return null;
  }

  String? _validateTotalChapters(String? value) {
    final String text = (value ?? '').trim();
    if (text.isEmpty) {
      return null;
    }
    final int? total = int.tryParse(text);
    if (total == null) {
      return tr('screen.work.work.edit.screen.use_digits_only');
    }
    final int? posted = int.tryParse(_chaptersPosted.text.trim());
    if (posted != null && total > 0 && posted > total) {
      return tr(
          'screen.work.work.edit.screen.fewer_than_chapters_posted_value1',
          <String, String>{'value1': '$posted'});
    }
    return null;
  }

  Widget _textField({
    required TextEditingController controller,
    required String label,
    String? helper,
    int maxLines = 1,
    bool digits = false,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        enabled: !_saving,
        maxLines: maxLines,
        keyboardType: digits ? TextInputType.number : TextInputType.text,
        inputFormatters: digits
            ? <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly]
            : null,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: validator,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<T> items,
    required String Function(T value) labelFor,
    required ValueChanged<T?> onChanged,
    Widget? prefix,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: <Widget>[
          if (prefix != null) ...<Widget>[prefix, const SizedBox(width: 8)],
          Expanded(
            child: DropdownButtonFormField<T>(
              initialValue: value,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
              ),
              items: items
                  .map(
                    (T item) => DropdownMenuItem<T>(
                      value: item,
                      child:
                          Text(labelFor(item), overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: _saving ? null : onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// Gives the palette for the current screen brightness.
class PaletteHolder {
  const PaletteHolder({required this.palette});

  final AppPalette palette;

  static PaletteHolder of(BuildContext context) {
    return PaletteHolder(
      palette:
          AppScope.of(context).themes.paletteFor(Theme.of(context).brightness),
    );
  }
}

class _EditSection extends StatelessWidget {
  const _EditSection({
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(subtitle!, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A row of stars that also clears with one more tap on the same star.
class _StarRating extends StatelessWidget {
  const _StarRating({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (int star = 1; star <= 5; star++)
          IconButton(
            tooltip: value == star
                ? tr('screen.work.work.edit.screen.clear_rating')
                : tr(
                    'screen.work.work.edit.screen.value1_star_value2',
                    <String, String>{
                        'value1': '$star',
                        'value2': star == 1 ? '' : 's'
                      }),
            icon: Icon(
              star <= (value ?? 0) ? Icons.star : Icons.star_border,
            ),
            onPressed: () => onChanged(value == star ? null : star),
          ),
        if (value != null)
          Text(
            tr('screen.looking.rereads.screen.value1_of',
                <String, String>{'value1': '$value'}),
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: value ?? now,
      firstDate: DateTime(1990),
      lastDate: DateTime(now.year + 2),
      helpText: label,
    );
    if (picked != null) {
      onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                value == null
                    ? tr('screen.bulk.bulk.bar.not_set')
                    : formatDate(value),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: tr('screen.work.work.edit.screen.choose_value1',
                  <String, String>{'value1': label}),
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              onPressed: () => _pick(context),
            ),
            if (value != null)
              IconButton(
                tooltip: tr('screen.work.work.edit.screen.clear_value1',
                    <String, String>{'value1': label}),
                icon: const Icon(Icons.clear, size: 18),
                onPressed: () => onChanged(null),
              ),
          ],
        ),
      ),
    );
  }
}

/// Chip editor for my bookmark tags and labels.
class TagEditor extends StatefulWidget {
  const TagEditor({
    super.key,
    required this.title,
    required this.hint,
    required this.values,
    required this.suggestions,
    required this.onAdd,
    required this.onRemove,
  });

  final String title;
  final String hint;
  final List<String> values;
  final List<String> suggestions;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  @override
  State<TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<TagEditor> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit(String value) {
    final String text = value.trim();
    if (text.isEmpty) {
      return;
    }
    widget.onAdd(text);
    _input.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final String query = _input.text.trim().toLowerCase();
    final List<String> matches = widget.suggestions
        .where((String name) {
          if (name.toLowerCase() == query) {
            return true;
          }
          if (query.isNotEmpty && !name.toLowerCase().contains(query)) {
            return false;
          }
          return !widget.values
              .any((String added) => added.toLowerCase() == name.toLowerCase());
        })
        .take(10)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(widget.title, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        if (widget.values.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: widget.values
                .map(
                  (String value) => InputChip(
                    label: Text(value),
                    onDeleted: () => widget.onRemove(value),
                    deleteButtonTooltipMessage: tr(
                        'screen.work.work.edit.screen.remove_value1',
                        <String, String>{'value1': value}),
                  ),
                )
                .toList(),
          ),
        const SizedBox(height: 6),
        TextField(
          controller: _input,
          decoration: InputDecoration(
            labelText: widget.hint,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: tr('screen.tags.tag.groups.screen.add_this_tag'),
              icon: const Icon(Icons.add),
              onPressed: () => _submit(_input.text),
            ),
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: _submit,
          onChanged: (String _) => setState(() {}),
        ),
        if (matches.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: matches
                .map(
                  (String name) => ActionChip(
                    label: Text(name),
                    tooltip: tr('screen.org.organize.screen.add_value1',
                        <String, String>{'value1': name}),
                    onPressed: () => _submit(name),
                  ),
                )
                .toList(),
          ),
        ],
      ],
    );
  }
}
