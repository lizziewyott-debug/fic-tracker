/// The Settings page "organize": Organize and look back.
library;

import 'package:flutter/material.dart';

import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../../duplicates/duplicates_screen.dart';
import '../../notes/author_notes_screen.dart';
import '../../tags/tag_groups_screen.dart';
import '../../org/organize_screen.dart';
import '../../reviews/reviews_screen.dart';
import '../../series/series_screen.dart';
import '../../tags/tag_rules_screen.dart';
import '../../taste/taste_screen.dart';
import '../../looking/badges_screen.dart';
import '../../looking/looking_back_screen.dart';
import '../../looking/rec_card_screen.dart';
import '../../looking/rereads_screen.dart';
import '../../looking/reading_calendar_screen.dart';
import '../../looking/word_replacements_screen.dart';
import '../../looking/year_in_review_screen.dart';
import '../../bulk/bulk_history_screen.dart';
import '../../bulk/trash_screen.dart';

/// The Organize and look back page of Settings.
List<Widget> settingsOrganizePage(SettingsPageContext c) {
  final BuildContext context = c.context;
  return <Widget>[
    SettingsCard(
      title: 'Organize and look back',
      children: <Widget>[
        const Text(
          'Shelves, a random pick, series, copies of the same fic, a '
          'clean-up list and blocked names. My taste shows what you '
          'rate high and low. Looking back has your reading calendar, '
          'rereads and the year in review.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-organize'),
              onPressed: () => OrganizeScreen.open(context),
              icon: const Icon(Icons.shelves, size: 18),
              label: const Text('Organize'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-looking-back'),
              onPressed: () => LookingBackScreen.open(context),
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: const Text('Looking back'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-series'),
              onPressed: () => SeriesScreen.open(context),
              icon: const Icon(Icons.library_books_outlined, size: 18),
              label: const Text('Series'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-duplicates'),
              onPressed: () => DuplicatesScreen.open(context),
              icon: const Icon(Icons.content_copy_outlined, size: 18),
              label: const Text('Copies of a fic'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-tag-rules'),
              onPressed: () => TagRulesScreen.open(context),
              icon: const Icon(Icons.rule_outlined, size: 18),
              label: const Text('Tag rules'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-reviews'),
              onPressed: () => ReviewsScreen.open(context),
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: const Text('My reviews'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-taste'),
              onPressed: () => TasteScreen.open(context),
              icon: const Icon(Icons.favorite_outline, size: 18),
              label: const Text('My taste'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-tag-groups'),
              onPressed: () => TagGroupsScreen.open(context),
              icon: const Icon(Icons.folder_special_outlined, size: 18),
              label: const Text('My tag groups'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-author-notes'),
              onPressed: () => AuthorNotesScreen.open(context),
              icon: const Icon(Icons.edit_note_outlined, size: 18),
              label: const Text('Author notes'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-reading-calendar'),
              onPressed: () => ReadingCalendarScreen.open(context),
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: const Text('Reading calendar'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-year-review'),
              onPressed: () => YearInReviewScreen.open(context),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Year in review'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-rec-cards'),
              onPressed: () => RecCardScreen.open(context),
              icon: const Icon(Icons.card_giftcard_outlined, size: 18),
              label: const Text('Rec cards'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-rereads'),
              onPressed: () => RereadsScreen.open(context),
              icon: const Icon(Icons.repeat_outlined, size: 18),
              label: const Text('Rereads'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-badges'),
              onPressed: () => BadgesScreen.open(context),
              icon: const Icon(Icons.military_tech_outlined, size: 18),
              label: const Text('Streaks and badges'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-word-replacements'),
              onPressed: () => WordReplacementsScreen.open(context),
              icon: const Icon(Icons.find_replace_outlined, size: 18),
              label: const Text('Word replacements'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-bulk-history'),
              onPressed: () => BulkHistoryScreen.open(context),
              icon: const Icon(Icons.history, size: 18),
              label: const Text('Recent bulk actions'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-trash'),
              onPressed: () => TrashScreen.open(context),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Trash'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
