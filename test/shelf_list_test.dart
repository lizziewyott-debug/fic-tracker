import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/share/shelf_list.dart';
import 'package:fic_tracker/core/share/share_file.dart';
import 'package:flutter_test/flutter_test.dart';

/// Texts in this file are made up. No real list, note or rating is used.
void main() {
  group('a friend\'s list', () {
    test('reads a Markdown list and keeps one row per AO3 id', () {
      const String text = '''
# My recs

- [A Good Fic](https://archiveofourown.org/works/123)
- [Another Fic](https://archiveofourown.org/works/456)
- [The same fic again](https://archiveofourown.org/works/123)
- [Not an AO3 fic](https://example.com/something)
[No title here](https://archiveofourown.org/works/789)
''';

      final ShelfList list = ShelfList.fromText(text, fileName: 'recs.md');

      expect(list.source, ShelfSource.markdown);
      expect(list.entries.map((ShelfEntry e) => e.ao3Id),
          <String>['123', '456', '789']);
      expect(list.entries.first.title, 'A Good Fic');
      expect(list.entries.last.title, 'No title here');
      expect(list.skippedLines, 1, reason: 'the example.com link');
      expect(list.problems, isEmpty);
    });

    test('reads an HTML page and keeps the link text as the title', () {
      const String text = '''
<html><body>
  <p>Fics I liked</p>
  <a href="https://archiveofourown.org/works/111">One Fic</a>
  <a href="/works/222">Two Fic</a>
  <a href="https://example.com/about">About me</a>
</body></html>
''';

      final ShelfList list = ShelfList.fromText(text, fileName: 'recs.html');

      expect(list.source, ShelfSource.html);
      expect(
          list.entries.map((ShelfEntry e) => e.ao3Id), <String>['111', '222']);
      expect(list.entries.first.title, 'One Fic');
      expect(list.entries.last.title, 'Two Fic');
      expect(list.skippedLines, 0, reason: 'only AO3 links count as skipped');
    });

    test('reads a plain list of addresses', () {
      const String text = '''
https://archiveofourown.org/works/111
https://archiveofourown.org/works/222
https://example.com/not-a-fic
''';

      final ShelfList list = ShelfList.fromText(text, fileName: 'list.txt');

      expect(list.source, ShelfSource.plainList);
      expect(
          list.entries.map((ShelfEntry e) => e.ao3Id), <String>['111', '222']);
      expect(list.entries.first.title, 'Fic 111');
      expect(list.skippedLines, 1);
    });

    test('reads this app\'s share file and never keeps a note or a rating', () {
      final String text = shareFileJson(
        works: <Work>[
          const Work(
            title: 'A Shared Fic',
            ao3Id: '321',
            notes: 'my private note',
            personalRating: 5,
          ),
        ],
        fields: <ShareField>{
          ShareField.title,
          ShareField.author,
          ShareField.link,
        },
      );

      final ShelfList list =
          ShelfList.fromText(text, fileName: 'fic-tracker-share.json');

      expect(list.source, ShelfSource.appShareFile);
      expect(list.entries.single.ao3Id, '321');
      expect(list.entries.single.title, 'A Shared Fic');
      expect(text, isNot(contains('my private note')));
      expect(text, isNot(contains('rating')));
    });

    test('refuses a share file from a newer app with one plain line', () {
      const String text =
          '{"format":"fic-tracker-share","version":99,"works":[]}';

      final ShelfList list = ShelfList.fromText(text, fileName: 'share.json');

      expect(list.entries, isEmpty);
      expect(list.problems.single, contains('newer Fic Tracker'));
    });

    test('says so when the file is empty', () {
      final ShelfList list = ShelfList.fromText('   ');

      expect(list.entries, isEmpty);
      expect(list.problems.single, contains('empty'));
    });
  });

  group('the preview', () {
    test('splits new, already mine and gone from AO3', () async {
      const String text = '''
https://archiveofourown.org/works/111
https://archiveofourown.org/works/222
https://archiveofourown.org/works/333
https://example.com/nope
''';
      final ShelfList list = ShelfList.fromText(text);

      final ShelfPreview preview = await previewEntries(
        list,
        (String ao3Id) async => switch (ao3Id) {
          '111' => const Work(title: 'Mine', ao3Id: '111'),
          '333' => const Work(
              title: 'Gone',
              ao3Id: '333',
              isDeletedOnAo3: true,
            ),
          _ => null,
        },
      );

      expect(preview.newOnes.single.ao3Id, '222');
      expect(preview.alreadyHave.single.ao3Id, '111');
      expect(preview.gone.single.ao3Id, '333');
      expect(preview.notAo3, 1);
      expect(preview.total, 3);
    });

    test('writes nothing', () async {
      final List<String> asked = <String>[];
      final ShelfList list =
          ShelfList.fromText('https://archiveofourown.org/works/9');

      await previewEntries(list, (String ao3Id) async {
        asked.add(ao3Id);
        return null;
      });

      expect(asked, <String>['9'],
          reason: 'the preview only asks; it never adds');
    });
  });
}
