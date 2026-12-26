/// Reading Bingo: several cards, automatic marks from my library, editable
/// templates and a yearly archive. Nothing leaves the device.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/main_screens/bingo.dart';
import '../../core/models/work.dart';
import '../common/report_widgets.dart';

class BingoScreen extends StatefulWidget {
  const BingoScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const BingoScreen(),
    ));
  }

  @override
  State<BingoScreen> createState() => _BingoScreenState();
}

class _BingoScreenState extends State<BingoScreen> {
  BingoLibraryStore? _store;
  List<BingoCardData> _cards = <BingoCardData>[];
  List<BingoTemplate> _templates = <BingoTemplate>[];
  List<Work> _works = <Work>[];
  String? _selectedId;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      final AppScope scope = AppScope.of(context);
      _store = BingoLibraryStore(scope.settingsDao);
      _load(scope);
    }
  }

  Future<void> _load(AppScope scope) async {
    final List<BingoCardData> cards = await _store!.loadCards();
    final List<BingoTemplate> templates = await _store!.loadTemplates();
    final List<Work> works = await scope.workDao.all();
    if (!mounted) {
      return;
    }
    final List<BingoCardData> marked = <BingoCardData>[
      for (final BingoCardData card in cards)
        card.copyWith(card: card.card.withAutoMarks(works)),
    ];
    final Iterable<BingoCardData> active =
        marked.where((BingoCardData c) => !c.archived);
    setState(() {
      _cards = marked;
      _templates = templates;
      _works = works;
      _selectedId = active.isEmpty ? null : active.first.id;
      _loading = false;
    });
  }

  BingoCardData? get _active {
    for (final BingoCardData card in _cards) {
      if (card.id == _selectedId) {
        return card;
      }
    }
    return null;
  }

  Future<void> _saveCards(List<BingoCardData> next) async {
    setState(() => _cards = next);
    await _store!.saveCards(next);
  }

  Future<void> _updateActive(BingoCard card) async {
    final String? id = _selectedId;
    if (id == null) {
      return;
    }
    final BingoCard marked = card.withAutoMarks(_works);
    await _saveCards(<BingoCardData>[
      for (final BingoCardData c in _cards)
        if (c.id == id) c.copyWith(card: marked) else c,
    ]);
  }

  Future<void> _newCard() async {
    final _NewCardResult? result = await showDialog<_NewCardResult>(
      context: context,
      builder: (BuildContext context) => _NewCardDialog(
        templates: _templates,
        year: DateTime.now().year,
      ),
    );
    if (result == null || result.name.trim().isEmpty || !mounted) {
      return;
    }
    final BingoTemplate template = _templates.firstWhere(
      (BingoTemplate t) => t.id == result.templateId,
      orElse: () => BingoTemplate.classic(),
    );
    final BingoCardData card = BingoLibraryStore.newCard(
      name: result.name,
      year: result.year,
      card: template.toCard().withAutoMarks(_works),
    );
    await _saveCards(<BingoCardData>[..._cards, card]);
    if (mounted) {
      setState(() => _selectedId = card.id);
    }
  }

  Future<void> _archiveActive() async {
    final BingoCardData? active = _active;
    if (active == null) {
      return;
    }
    final List<BingoCardData> next = <BingoCardData>[
      for (final BingoCardData c in _cards)
        if (c.id == active.id)
          c.copyWith(archived: true, archivedAt: DateTime.now())
        else
          c,
    ];
    await _saveCards(next);
    if (!mounted) {
      return;
    }
    final Iterable<BingoCardData> remaining =
        next.where((BingoCardData c) => !c.archived);
    setState(() {
      _selectedId = remaining.isEmpty ? null : remaining.first.id;
    });
  }

  Future<void> _saveCurrentAsTemplate() async {
    final BingoCardData? active = _active;
    if (active == null) {
      return;
    }
    final String? name = await _askName(
      tr('bingo.action.name_template'),
      '',
    );
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    final BingoTemplate template = BingoTemplate(
      id: BingoLibraryStore.newTemplateId(),
      name: name.trim(),
      squares: <BingoSquare>[
        for (final BingoSquare s in active.card.squares)
          BingoSquare(s.text, rule: s.rule),
      ],
    );
    final List<BingoTemplate> next = <BingoTemplate>[..._templates, template];
    await _store!.saveTemplates(next);
    if (!mounted) {
      return;
    }
    setState(() => _templates = next);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(tr('bingo.action.template_saved',
            <String, String>{'value1': template.name})),
      ),
    );
  }

  Future<void> _openTemplates() async {
    final BingoCardData? active = _active;
    final _TemplatesResult? result = await showDialog<_TemplatesResult>(
      context: context,
      builder: (BuildContext context) => _TemplatesDialog(
        templates: _templates,
        currentSquares: active?.card.squares ?? const <BingoSquare>[],
      ),
    );
    if (result == null || !mounted) {
      return;
    }
    await _store!.saveTemplates(result.templates);
    if (!mounted) {
      return;
    }
    setState(() => _templates = result.templates);
    final BingoTemplate? use = result.useTemplate;
    if (use != null) {
      final BingoCardData card = BingoLibraryStore.newCard(
        name: use.name,
        year: DateTime.now().year,
        card: use.toCard().withAutoMarks(_works),
      );
      await _saveCards(<BingoCardData>[..._cards, card]);
      if (mounted) {
        setState(() => _selectedId = card.id);
      }
    }
  }

  Future<void> _editSquare(int index, BingoSquare square) async {
    final _SquareEdit? result = await showDialog<_SquareEdit>(
      context: context,
      builder: (BuildContext context) =>
          _SquareEditDialog(square: square, index: index),
    );
    if (result == null || result.text.trim().isEmpty || !mounted) {
      return;
    }
    final BingoCardData? active = _active;
    if (active == null) {
      return;
    }
    BingoCard next = active.card.setText(index, result.text).setRule(
          index,
          result.rule,
        );
    if (result.clearManual) {
      next = next.clearManual(index);
    }
    await _updateActive(next);
  }

  Future<void> _resetActive() async {
    final BingoCardData? active = _active;
    if (active == null) {
      return;
    }
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.bingo.bingo.screen.back_to_the_default_card')),
        content:
            Text(tr('screen.bingo.bingo.screen.your_marks_on_this_card_are')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.bingo.bingo.screen.reset')),
          ),
        ],
      ),
    );
    if (yes == true) {
      await _updateActive(BingoCard.fresh());
    }
  }

  Future<String?> _askName(String title, String start) async {
    final TextEditingController field = TextEditingController(text: start);
    return showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const ValueKey<String>('bingo-name-field'),
          controller: field,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('common.name')),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(field.text),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ReportScaffold(
        title: tr('main.bingo.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    final List<BingoCardData> activeCards = <BingoCardData>[
      for (final BingoCardData c in _cards)
        if (!c.archived) c,
    ];
    final List<BingoCardData> archived = <BingoCardData>[
      for (final BingoCardData c in _cards)
        if (c.archived) c,
    ]..sort((BingoCardData a, BingoCardData b) {
        final int year = b.year.compareTo(a.year);
        return year != 0 ? year : a.name.compareTo(b.name);
      });
    final BingoCardData? active = _active;
    return ReportScaffold(
      title: tr('main.bingo.title'),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('bingo-templates'),
          tooltip: tr('bingo.action.templates'),
          onPressed: _openTemplates,
          icon: const Icon(Icons.dashboard_outlined),
        ),
        IconButton(
          key: const ValueKey<String>('bingo-new-card'),
          tooltip: tr('bingo.action.new_card'),
          onPressed: _newCard,
          icon: const Icon(Icons.add),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SectionCard(
            title: tr('bingo.section.cards'),
            children: <Widget>[
              if (activeCards.isEmpty)
                EmptyLine(tr('bingo.no_active_cards'))
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: DropdownButton<String>(
                        key: const ValueKey<String>('bingo-card-select'),
                        isExpanded: true,
                        value: activeCards
                                .any((BingoCardData c) => c.id == _selectedId)
                            ? _selectedId
                            : activeCards.first.id,
                        items: <DropdownMenuItem<String>>[
                          for (final BingoCardData c in activeCards)
                            DropdownMenuItem<String>(
                              value: c.id,
                              child: Text(
                                '${c.name} (${c.year})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (String? id) {
                          if (id != null) {
                            setState(() => _selectedId = id);
                          }
                        },
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('bingo-save-template'),
                      onPressed: active == null ? null : _saveCurrentAsTemplate,
                      icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                      label: Text(tr('bingo.action.save_template')),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('bingo-archive-card'),
                      onPressed: active == null ? null : _archiveActive,
                      icon: const Icon(Icons.archive_outlined, size: 18),
                      label: Text(tr('bingo.action.archive_card')),
                    ),
                    IconButton(
                      tooltip: tr('screen.bingo.bingo.screen.reset'),
                      onPressed: active == null ? null : _resetActive,
                      icon: const Icon(Icons.restart_alt),
                    ),
                  ],
                ),
            ],
          ),
          if (active != null)
            SectionCard(
              title: active.name,
              note: tr(
                'screen.bingo.bingo.screen.value1_of_25_squares_marked_tap',
                <String, String>{'value1': '${active.card.doneCount}'},
              ),
              children: <Widget>[
                _CardGrid(
                  card: active.card,
                  onTap: (int i) => _updateActive(active.card.toggle(i)),
                  onEdit: (int i) => _editSquare(i, active.card.squares[i]),
                ),
              ],
            ),
          SectionCard(
            title: tr('bingo.section.archive'),
            note: tr('bingo.archive.note'),
            children: <Widget>[
              if (archived.isEmpty)
                EmptyLine(tr('bingo.archive.empty'))
              else
                for (final BingoCardData card in archived)
                  Material(
                    type: MaterialType.transparency,
                    child: ExpansionTile(
                      key: ValueKey<String>('bingo-archived-${card.id}'),
                      tilePadding: EdgeInsets.zero,
                      title: Text('${card.year} · ${card.name}'),
                      subtitle: Text(
                        tr('bingo.archive.marks_value1', <String, String>{
                          'value1': '${card.card.doneCount}'
                        }),
                      ),
                      children: <Widget>[
                        _CardGrid(card: card.card, readOnly: true),
                      ],
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardGrid extends StatelessWidget {
  const _CardGrid({
    required this.card,
    this.onTap,
    this.onEdit,
    this.readOnly = false,
  });

  final BingoCard card;
  final ValueChanged<int>? onTap;
  final ValueChanged<int>? onEdit;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 5,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.1,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: <Widget>[
        for (int i = 0; i < card.squares.length; i++)
          _Square(
            square: card.squares[i],
            index: i,
            onTap: readOnly || onTap == null ? null : () => onTap!(i),
            onEdit: readOnly || onEdit == null ? null : () => onEdit!(i),
          ),
      ],
    );
  }
}

class _Square extends StatelessWidget {
  const _Square({
    required this.square,
    required this.index,
    required this.onTap,
    required this.onEdit,
  });

  final BingoSquare square;
  final int index;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool auto =
        square.manual == null && square.text != 'FREE SPACE' && square.done;
    return Semantics(
      button: onTap != null,
      toggled: square.done,
      label: tr('screen.export.import.screen.value1_value2', <String, String>{
        'value1': square.text,
        'value2': square.done ? tr('screen.bingo.bingo.screen.marked') : ''
      }),
      child: Tooltip(
        message: square.done
            ? tr('screen.bingo.bingo.screen.marked_tap_to_clear')
            : tr('screen.bingo.bingo.screen.tap_to_mark'),
        child: InkWell(
          key: ValueKey<String>('bingo-square-$index'),
          onTap: onTap,
          onLongPress: onEdit,
          onSecondaryTap: onEdit,
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: square.done
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: square.done
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
                child: Text(
                  square.text,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: square.done ? FontWeight.w700 : null,
                    color: square.done
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
              if (auto)
                Positioned(
                  right: 3,
                  top: 3,
                  child: Icon(
                    Icons.auto_awesome,
                    size: 10,
                    color: theme.colorScheme.primary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SquareEdit {
  const _SquareEdit({
    required this.text,
    required this.rule,
    required this.clearManual,
  });

  final String text;
  final String rule;
  final bool clearManual;
}

class _SquareEditDialog extends StatefulWidget {
  const _SquareEditDialog({required this.square, required this.index});

  final BingoSquare square;
  final int index;

  @override
  State<_SquareEditDialog> createState() => _SquareEditDialogState();
}

class _SquareEditDialogState extends State<_SquareEditDialog> {
  late final TextEditingController _text =
      TextEditingController(text: widget.square.text);
  late final TextEditingController _rule =
      TextEditingController(text: widget.square.rule);

  @override
  void dispose() {
    _text.dispose();
    _rule.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('screen.bingo.bingo.screen.square_text')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('bingo-square-text'),
              controller: _text,
              autofocus: true,
              decoration: InputDecoration(
                labelText:
                    tr('screen.bingo.bingo.screen.what_this_square_asks'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey<String>('bingo-square-rule'),
              controller: _rule,
              decoration: InputDecoration(
                labelText: tr('bingo.square.auto_tag'),
                helperText: tr('bingo.square.auto_tag_help'),
              ),
            ),
            if (widget.square.manual != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                tr('bingo.square.my_override'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              TextButton(
                key: const ValueKey<String>('bingo-square-auto'),
                onPressed: () => Navigator.of(context).pop(_SquareEdit(
                  text: _text.text,
                  rule: _rule.text,
                  clearManual: true,
                )),
                child: Text(tr('bingo.square.use_automatic')),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          key: const ValueKey<String>('bingo-square-save'),
          onPressed: () => Navigator.of(context).pop(_SquareEdit(
            text: _text.text,
            rule: _rule.text,
            clearManual: false,
          )),
          child: Text(tr('common.save')),
        ),
      ],
    );
  }
}

class _NewCardResult {
  const _NewCardResult({
    required this.name,
    required this.year,
    required this.templateId,
  });

  final String name;
  final int year;
  final String templateId;
}

class _NewCardDialog extends StatefulWidget {
  const _NewCardDialog({required this.templates, required this.year});

  final List<BingoTemplate> templates;
  final int year;

  @override
  State<_NewCardDialog> createState() => _NewCardDialogState();
}

class _NewCardDialogState extends State<_NewCardDialog> {
  final TextEditingController _name = TextEditingController();
  late final TextEditingController _year =
      TextEditingController(text: '${widget.year}');
  late String _templateId = widget.templates.first.id;

  @override
  void dispose() {
    _name.dispose();
    _year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('bingo.action.new_card')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('bingo-new-name'),
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('common.name')),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('bingo-new-year'),
            controller: _year,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('bingo.field.year')),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: const ValueKey<String>('bingo-new-template'),
            initialValue: _templateId,
            decoration: InputDecoration(labelText: tr('bingo.field.template')),
            items: <DropdownMenuItem<String>>[
              for (final BingoTemplate template in widget.templates)
                DropdownMenuItem<String>(
                  value: template.id,
                  child: Text(template.name),
                ),
            ],
            onChanged: (String? value) {
              if (value != null) {
                setState(() => _templateId = value);
              }
            },
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          key: const ValueKey<String>('bingo-new-create'),
          onPressed: () {
            final int year =
                int.tryParse(_year.text.trim()) ?? DateTime.now().year;
            Navigator.of(context).pop(_NewCardResult(
              name: _name.text.trim().isEmpty
                  ? tr('bingo.default_card_name')
                  : _name.text,
              year: year,
              templateId: _templateId,
            ));
          },
          child: Text(tr('bingo.action.create_card')),
        ),
      ],
    );
  }
}

class _TemplatesResult {
  const _TemplatesResult({required this.templates, this.useTemplate});

  final List<BingoTemplate> templates;
  final BingoTemplate? useTemplate;
}

class _TemplatesDialog extends StatefulWidget {
  const _TemplatesDialog({
    required this.templates,
    required this.currentSquares,
  });

  final List<BingoTemplate> templates;
  final List<BingoSquare> currentSquares;

  @override
  State<_TemplatesDialog> createState() => _TemplatesDialogState();
}

class _TemplatesDialogState extends State<_TemplatesDialog> {
  late List<BingoTemplate> _templates =
      List<BingoTemplate>.of(widget.templates);
  BingoTemplate? _useTemplate;
  bool _changed = false;

  Future<void> _newTemplate() async {
    final String? name = await _ask(
      context,
      tr('bingo.action.name_template'),
      '',
    );
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    final BingoTemplate template = BingoTemplate(
      id: BingoLibraryStore.newTemplateId(),
      name: name.trim(),
      squares: widget.currentSquares.length == 25
          ? <BingoSquare>[
              for (final BingoSquare s in widget.currentSquares)
                BingoSquare(s.text, rule: s.rule),
            ]
          : <BingoSquare>[
              for (final String text in kDefaultBingoSquares) BingoSquare(text),
            ],
    );
    setState(() {
      _templates = <BingoTemplate>[..._templates, template];
      _changed = true;
    });
  }

  Future<void> _edit(BingoTemplate template) async {
    final BingoTemplate? updated = await showDialog<BingoTemplate>(
      context: context,
      builder: (BuildContext context) =>
          _TemplateEditorDialog(template: template),
    );
    if (updated == null || !mounted) {
      return;
    }
    setState(() {
      _templates = <BingoTemplate>[
        for (final BingoTemplate t in _templates)
          if (t.id == updated.id) updated else t,
      ];
      _changed = true;
    });
  }

  void _close() {
    Navigator.of(context).pop(
      _changed || _useTemplate != null
          ? _TemplatesResult(templates: _templates, useTemplate: _useTemplate)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('bingo.action.templates')),
      content: SizedBox(
        width: 460,
        height: 380,
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                children: <Widget>[
                  for (final BingoTemplate template in _templates)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(template.name),
                      subtitle: Text(template.id == 'classic'
                          ? tr('bingo.template.classic')
                          : tr('bingo.template.custom')),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          TextButton(
                            key: ValueKey<String>(
                                'bingo-template-use-${template.id}'),
                            onPressed: () {
                              _useTemplate = template;
                              _close();
                            },
                            child: Text(tr('bingo.template.use')),
                          ),
                          IconButton(
                            key: ValueKey<String>(
                                'bingo-template-edit-${template.id}'),
                            tooltip: tr('bingo.template.edit'),
                            onPressed: () => _edit(template),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('bingo-template-new'),
              onPressed: _newTemplate,
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('bingo.template.new_from_card')),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('bingo-templates-close'),
          onPressed: _close,
          child: Text(tr('common.done')),
        ),
      ],
    );
  }
}

class _TemplateEditorDialog extends StatefulWidget {
  const _TemplateEditorDialog({required this.template});

  final BingoTemplate template;

  @override
  State<_TemplateEditorDialog> createState() => _TemplateEditorDialogState();
}

class _TemplateEditorDialogState extends State<_TemplateEditorDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.template.name);
  late List<BingoSquare> _squares =
      List<BingoSquare>.of(widget.template.effectiveSquares);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _editSquare(int index) async {
    final BingoSquare square = _squares[index];
    final TextEditingController text = TextEditingController(text: square.text);
    final TextEditingController rule = TextEditingController(text: square.rule);
    final BingoSquare? result = await showDialog<BingoSquare>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.bingo.bingo.screen.square_text')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: text,
              autofocus: true,
              decoration: InputDecoration(
                labelText:
                    tr('screen.bingo.bingo.screen.what_this_square_asks'),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: rule,
              decoration: InputDecoration(
                labelText: tr('bingo.square.auto_tag'),
                helperText: tr('bingo.square.auto_tag_help'),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(
              BingoSquare(
                text.text.trim().isEmpty ? square.text : text.text.trim(),
                rule: rule.text.trim(),
              ),
            ),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    if (result == null || !mounted) {
      return;
    }
    setState(() {
      _squares = <BingoSquare>[..._squares]..[index] = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('bingo.template.edit')),
      content: SizedBox(
        width: 460,
        height: 430,
        child: Column(
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('bingo-template-name'),
              controller: _name,
              decoration: InputDecoration(labelText: tr('common.name')),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: GridView.count(
                crossAxisCount: 5,
                childAspectRatio: 1.2,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                children: <Widget>[
                  for (int i = 0; i < _squares.length; i++)
                    InkWell(
                      key: ValueKey<String>('bingo-template-square-$i'),
                      onTap: () => _editSquare(i),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _squares[i].text,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                ],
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
        FilledButton(
          key: const ValueKey<String>('bingo-template-save'),
          onPressed: () => Navigator.of(context).pop(widget.template.copyWith(
            name: _name.text.trim().isEmpty
                ? widget.template.name
                : _name.text.trim(),
            squares: _squares,
          )),
          child: Text(tr('common.save')),
        ),
      ],
    );
  }
}

Future<String?> _ask(BuildContext context, String title, String start) {
  final TextEditingController field = TextEditingController(text: start);
  return showDialog<String>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const ValueKey<String>('bingo-name-field'),
        controller: field,
        autofocus: true,
        decoration: InputDecoration(labelText: tr('common.name')),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(field.text),
          child: Text(tr('common.save')),
        ),
      ],
    ),
  );
}
