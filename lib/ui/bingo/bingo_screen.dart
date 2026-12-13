/// Reading Bingo: my saved 5x5 card. Tap a square to mark it. Nothing leaves
/// the device.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/main_screens/bingo.dart';
import '../common/report_widgets.dart';
import '../../core/i18n/strings.dart';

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
  BingoCard? _card;
  BingoStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      _store = BingoStore.fromSettings(AppScope.of(context).settingsDao);
      _load();
    }
  }

  Future<void> _load() async {
    final BingoCard card = await _store!.load();
    if (!mounted) {
      return;
    }
    setState(() => _card = card);
  }

  Future<void> _save(BingoCard card) async {
    setState(() => _card = card);
    await _store!.save(card);
  }

  Future<void> _editSquare(int index, BingoSquare square) async {
    final TextEditingController controller =
        TextEditingController(text: square.text);
    final String? text = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.bingo.bingo.screen.square_text')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
              labelText: tr('screen.bingo.bingo.screen.what_this_square_asks')),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) {
      return;
    }
    await _save(_card!.setText(index, text));
  }

  Future<void> _reset() async {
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
      await _save(_card!.reset());
    }
  }

  @override
  Widget build(BuildContext context) {
    final BingoCard? card = _card;
    if (card == null) {
      return ReportScaffold(
        title: tr('main.bingo.title'),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    return ReportScaffold(
      title: tr('main.bingo.title'),
      actions: <Widget>[
        IconButton(
          tooltip: tr('screen.bingo.bingo.screen.back_to_the_default_card_7'),
          onPressed: _reset,
          icon: const Icon(Icons.restart_alt),
        ),
      ],
      child: Column(
        children: <Widget>[
          SectionCard(
            title: tr('screen.bingo.bingo.screen.my_card'),
            note: tr(
                'screen.bingo.bingo.screen.value1_of_25_squares_marked_tap',
                <String, String>{'value1': '${card.doneCount}'}),
            children: <Widget>[
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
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
                          onTap: () => _save(card.toggle(i)),
                          onEdit: () => _editSquare(i, card.squares[i]),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ],
      ),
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
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Semantics(
      button: true,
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
          onTap: onTap,
          onLongPress: onEdit,
          onSecondaryTap: onEdit,
          borderRadius: BorderRadius.circular(8),
          child: Container(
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
        ),
      ),
    );
  }
}
