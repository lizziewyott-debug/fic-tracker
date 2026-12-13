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
import '../../../core/i18n/strings.dart';

/// The Organize and look back page of Settings.
List<Widget> settingsOrganizePage(SettingsPageContext c) {
  final BuildContext context = c.context;
  return <Widget>[
    SettingsCard(
      title: tr('settings.organize.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.organize.page.shelves_random_pick_series_copies_of'),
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
              label: Text(tr('settings.organize.open')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-looking-back'),
              onPressed: () => LookingBackScreen.open(context),
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: Text(tr('settings.organize.lookingBack')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-series'),
              onPressed: () => SeriesScreen.open(context),
              icon: const Icon(Icons.library_books_outlined, size: 18),
              label: Text(tr('settings.organize.series')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-duplicates'),
              onPressed: () => DuplicatesScreen.open(context),
              icon: const Icon(Icons.content_copy_outlined, size: 18),
              label: Text(tr('settings.organize.copies')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-tag-rules'),
              onPressed: () => TagRulesScreen.open(context),
              icon: const Icon(Icons.rule_outlined, size: 18),
              label: Text(tr('settings.organize.tagRules')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-reviews'),
              onPressed: () => ReviewsScreen.open(context),
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: Text(tr('settings.organize.reviews')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-taste'),
              onPressed: () => TasteScreen.open(context),
              icon: const Icon(Icons.favorite_outline, size: 18),
              label: Text(tr('settings.organize.taste')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-tag-groups'),
              onPressed: () => TagGroupsScreen.open(context),
              icon: const Icon(Icons.folder_special_outlined, size: 18),
              label: Text(tr('screen.stats.fandom.stats.screen.my_tag_groups')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-author-notes'),
              onPressed: () => AuthorNotesScreen.open(context),
              icon: const Icon(Icons.edit_note_outlined, size: 18),
              label: Text(tr('settings.organize.authorNotes')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-reading-calendar'),
              onPressed: () => ReadingCalendarScreen.open(context),
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: Text(tr('settings.organize.calendar')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-year-review'),
              onPressed: () => YearInReviewScreen.open(context),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: Text(tr('settings.organize.year')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-rec-cards'),
              onPressed: () => RecCardScreen.open(context),
              icon: const Icon(Icons.card_giftcard_outlined, size: 18),
              label: Text(tr('settings.organize.recCards')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-rereads'),
              onPressed: () => RereadsScreen.open(context),
              icon: const Icon(Icons.repeat_outlined, size: 18),
              label: Text(tr('settings.organize.rereads')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-badges'),
              onPressed: () => BadgesScreen.open(context),
              icon: const Icon(Icons.military_tech_outlined, size: 18),
              label: Text(tr('settings.organize.badges')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-word-replacements'),
              onPressed: () => WordReplacementsScreen.open(context),
              icon: const Icon(Icons.find_replace_outlined, size: 18),
              label: Text(tr('settings.organize.replacements')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-bulk-history'),
              onPressed: () => BulkHistoryScreen.open(context),
              icon: const Icon(Icons.history, size: 18),
              label: Text(tr('settings.organize.bulkHistory')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-trash'),
              onPressed: () => TrashScreen.open(context),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: Text(tr('settings.organize.trash')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
