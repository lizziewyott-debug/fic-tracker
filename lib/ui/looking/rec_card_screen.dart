/// A rec card for one work: title, author, link and my own recommendation.
/// "Copy" puts plain text on the clipboard, ready for a message.
/// My private note goes in only when I tick the box.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/work.dart';
import 'work_picker.dart';

class RecCardScreen extends StatefulWidget {
  const RecCardScreen({super.key, this.work});

  final Work? work;

  static Future<void> open(BuildContext context, {Work? work}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RecCardScreen(work: work),
      ),
    );
  }

  @override
  State<RecCardScreen> createState() => _RecCardScreenState();
}

class _RecCardScreenState extends State<RecCardScreen> {
  final TextEditingController _recommendation = TextEditingController();
  Work? _work;
  bool _includeNote = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _work = widget.work;
  }

  @override
  void dispose() {
    _recommendation.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final Work? work =
        await pickWork(context, title: 'Which work do you recommend?');
    if (work != null && mounted) {
      setState(() => _work = work);
    }
  }

  String get _cardText {
    final Work? work = _work;
    if (work == null) {
      return '';
    }
    final StringBuffer text = StringBuffer()
      ..writeln(work.title)
      ..writeln('by ${work.authorLine}');
    if ((work.workUrl ?? '').isNotEmpty) {
      text.writeln(work.workUrl);
    }
    final String rec = _recommendation.text.trim();
    if (rec.isNotEmpty) {
      text
        ..writeln()
        ..writeln('Why I recommend it: $rec');
    }
    final String note = (work.notes ?? '').trim();
    if (_includeNote && note.isNotEmpty) {
      text
        ..writeln()
        ..writeln('My note: $note');
    }
    return text.toString().trim();
  }

  Future<void> _copy() async {
    if (_work == null) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: _cardText));
    if (!mounted) {
      return;
    }
    setState(() => _copied = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _includeNote
              ? 'Card copied, with your note.'
              : 'Card copied without your private note.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Work? work = _work;
    return Scaffold(
      appBar: AppBar(title: const Text('Rec card')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      work == null ? 'No work chosen yet.' : work.title,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  OutlinedButton(
                    key: const ValueKey<String>('choose-rec-work'),
                    onPressed: _choose,
                    child: Text(work == null ? 'Choose a work' : 'Change'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey<String>('rec-text'),
                controller: _recommendation,
                minLines: 3,
                maxLines: 6,
                onChanged: (_) => setState(() => _copied = false),
                decoration: const InputDecoration(
                  labelText: 'Why I recommend it',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey<String>('rec-include-note'),
                contentPadding: EdgeInsets.zero,
                value: _includeNote,
                onChanged: (bool value) => setState(() => _includeNote = value),
                title: const Text('Include my private note'),
                subtitle: const Text(
                  'Off by default. The note is private and should not go to '
                  'other people unless you choose it.',
                ),
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: work == null
                      ? Text(
                          'Choose a work to see the card.',
                          style: theme.textTheme.bodyMedium,
                        )
                      : Text(
                          _cardText,
                          style: theme.textTheme.bodyMedium,
                        ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('copy-rec-card'),
                    onPressed: work == null ? null : _copy,
                    icon: const Icon(Icons.copy_all_outlined),
                    label: Text(_copied ? 'Copied' : 'Copy the card text'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Nothing is posted anywhere. The text goes to your clipboard '
                'and you decide where it goes.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
