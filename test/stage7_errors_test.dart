/// Stage 7: plain-language errors, and the report that carries no library data.
library;

import 'dart:io';

import 'package:fic_tracker/core/errors/plain_problem.dart';
import 'package:fic_tracker/core/i18n/english_strings.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/common/problem_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

const List<String> _jargon = <String>[
  'exception',
  'sqlite',
  'errno',
  'stack trace',
  'os error',
  'null is not',
  'type \'',
  'databaseexception',
  'sockettexception',
  'formatexception',
];

void _expectPlain(PlainProblem problem) {
  expect(problem.whatHappened.trim(), isNotEmpty);
  expect(problem.whatIsSafe.trim(), isNotEmpty);
  expect(problem.whatToTry.trim(), isNotEmpty);
  final String lower = problem.message.toLowerCase();
  for (final String word in _jargon) {
    expect(lower, isNot(contains(word)),
        reason: 'plain message had technical text "$word": ${problem.message}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every kind of error is turned into plain words', () {
    final List<Object> errors = <Object>[
      const SocketException('Failed host lookup: example.invalid'),
      const FileSystemException('Cannot open file', '/no/such/file'),
      const FormatException('Unexpected character'),
      Exception('sqlite: no such table: works'),
      Exception('random failure with details'),
    ];
    for (final Object error in errors) {
      final PlainProblem problem = describeProblem(error, action: 'testing');
      _expectPlain(problem);
      expect(plainReason(error, action: 'testing'), problem.whatHappened);
    }
  });

  test(
      'each problem type says what is safe, and a report keeps details only '
      'in the report', () {
    final PlainProblem network = describeProblem(
        const SocketException('Failed host lookup'),
        action: 'checking for updates');
    expect(network.whatToTry.toLowerCase(), contains('connection'));
    expect(network.details, contains('SocketException'));

    final PlainProblem backup =
        describeProblem(Exception('The backup could not finish'));
    expect(backup.whatIsSafe.toLowerCase(), contains('safe'));
    expect(backup.whatToTry.trim(), isNotEmpty);

    final PlainProblem file =
        describeProblem(const FileSystemException('Permission denied'));
    expect(file.whatToTry.toLowerCase(), contains('folder'));

    final PlainProblem library =
        describeProblem(Exception('SQLite database is locked'));
    expect(library.whatHappened.toLowerCase(), contains('library'));

    final PlainProblem generic =
        describeProblem(StateError('bad state'), action: 'opening the page');
    expect(generic.whatHappened, contains('opening the page'));
    expect(generic.reportText, contains('What happened:'));
    expect(generic.reportText, contains('What is safe:'));
    expect(generic.reportText, contains('What to try:'));
  });

  test('all plain error strings are translated keys', () {
    for (final String key in kEnglishStrings.keys) {
      if (key.startsWith('error.') ||
          key.startsWith('whats_new.') ||
          key.startsWith('rollback.') ||
          key.startsWith('performance.')) {
        expect(kEnglishStrings[key]!.trim(), isNotEmpty, reason: key);
      }
    }
  });

  testWidgets('Report a Problem shows a plain report and copies it',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
    });
    addTearDown(library.dispose);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    const PlainProblem problem = PlainProblem(
      whatHappened: 'The backup could not be finished.',
      whatIsSafe: 'Your library and your backups are safe.',
      whatToTry: 'Save the backup again, or choose another folder.',
      details: 'Internal details for the report',
    );

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.5.0',
      home: const Scaffold(
        body: SingleChildScrollView(
          child: ProblemNotice(
            problem: problem,
            doing: 'saving a backup',
          ),
        ),
      ),
    ));
    await settleAsync(tester);

    expect(find.text(problem.whatHappened), findsOneWidget);
    expect(find.text(problem.whatIsSafe), findsOneWidget);
    expect(find.text(problem.whatToTry), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('report-problem')));
    await settleAsync(tester);
    expect(find.byKey(const ValueKey<String>('report-problem-text')),
        findsOneWidget);
    final SelectableText report = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('report-problem-text')));
    final String text = report.data!;
    expect(text, contains('App version: 1.5.0'));
    expect(text, contains('Device type:'));
    expect(text, contains('What I was doing: saving a backup'));
    expect(text, contains(problem.whatHappened));
    expect(text.toLowerCase(), isNot(contains('sqlite')));

    await tester.tap(find.byKey(const ValueKey<String>('report-problem-copy')));
    await settleAsync(tester);
    expect(copied, isNotNull);
    expect(copied, contains('App version: 1.5.0'));
    expect(copied, contains(problem.whatHappened));
  });
}
