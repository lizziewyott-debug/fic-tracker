/// The question at the end of a fic, and Undo after "Mark as Read".
///
/// The question is shown on its own here, so a test needs no story file. The
/// reader calls the same function when I reach the last chapter.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/ui/reader/reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase database;
  late WorkDao workDao;

  setUp(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_auto_finish_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    workDao = WorkDao(database.db);
  });

  tearDown(() async {
    await database.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  /// A screen with one button that asks the question and keeps the answer.
  Widget harness({required void Function(bool?) onAnswer}) {
    return MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: FilledButton(
              key: const ValueKey<String>('ask'),
              onPressed: () async {
                final bool? yes = await askMarkFicRead(context);
                onAnswer(yes);
              },
              child: const Text('Ask'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the question says fic, and has both buttons', (
    WidgetTester tester,
  ) async {
    bool? answer;
    await tester.pumpWidget(harness(onAnswer: (bool? value) => answer = value));
    await tester.tap(find.byKey(const ValueKey<String>('ask')));
    await tester.pumpAndSettle();

    expect(find.text('Last chapter. Mark this fic as Read?'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('reader-mark-read-not-now')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('reader-mark-read')),
      findsOneWidget,
    );
    expect(find.textContaining('never changes your status without asking'),
        findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('reader-mark-read-not-now')),
    );
    await tester.pumpAndSettle();
    expect(answer, isFalse);
  });

  testWidgets('"Mark as Read" answers yes', (WidgetTester tester) async {
    bool? answer;
    await tester.pumpWidget(harness(onAnswer: (bool? value) => answer = value));
    await tester.tap(find.byKey(const ValueKey<String>('ask')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('reader-mark-read')));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  test('Undo puts the status, the finish date and the chapter back', () async {
    final int id = await workDao.insert(const Work(
      title: 'The Lantern Keeper',
      readingStatus: ReadingStatus.reading,
      currentChapter: 3,
      chaptersPosted: 5,
      chaptersTotal: 5,
    ));
    final Work before = (await workDao.findById(id))!;
    expect(before.dateFinished, isNull);

    // What the reader does when I press "Mark as Read".
    await workDao.setReadingStatus(id, ReadingStatus.read);
    await workDao.updateFields(id, <String, Object?>{
      'date_finished': DateTime(2026, 12, 12).millisecondsSinceEpoch,
      'current_chapter': 5,
    });
    final Work marked = (await workDao.findById(id))!;
    expect(marked.readingStatus, ReadingStatus.read);
    expect(marked.dateFinished, isNotNull);
    expect(marked.currentChapter, 5);

    await undoMarkFicRead(works: workDao, before: before);

    final Work back = (await workDao.findById(id))!;
    expect(back.readingStatus, ReadingStatus.reading);
    expect(back.dateFinished, isNull);
    expect(back.currentChapter, 3);
  });
}
