/// One signed-in request for a bookmarks page, kept as a sample.
///
/// This is a diagnosis, not a sync. It asks for page 1 of my bookmarks once,
/// through the same reader and the same one-request queue as everything else.
/// It never writes to the library, never flags a fic and never asks for a
/// second page. The answer is saved with the personal parts removed.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../ao3_urls.dart';
import '../fetch/ao3_client.dart';
import '../fetch/page_source.dart';
import '../fetch/request_gate.dart';
import '../fetch/webview_page_source.dart';
import 'ao3_sample.dart';

/// What one sample request gave.
class Ao3SampleOutcome {
  const Ao3SampleOutcome({this.sample, this.file, this.problem});

  /// The answer, with personal data removed. Null when AO3 did not answer.
  final Ao3Sample? sample;

  /// The saved JSON file. Null when nothing could be saved.
  final File? file;

  /// Plain words about a failure, such as a network problem.
  final String? problem;

  bool get saved => file != null;
}

/// Takes one sample from AO3 and saves it.
class Ao3SampleService {
  Ao3SampleService({
    required this.source,
    required this.folder,
    this.username,
  });

  final Ao3PageSource source;

  /// The signed-in AO3 user name. AO3 needs the real name in the address.
  final String? username;

  /// Where the sample file goes, for example `<app folder>/ao3-samples`.
  final Directory folder;

  /// Makes one request for page 1 of the bookmarks and saves the answer.
  ///
  /// A block or a "retry later" is still an answer worth saving, so it is kept
  /// and reported as usual. No exception leaves this method: a problem becomes
  /// [Ao3SampleOutcome.problem].
  Future<Ao3SampleOutcome> captureBookmarks() async {
    final Ao3SampleRecorder recorder = Ao3SampleRecorder(folder: folder);

    void capture(
      int status,
      Map<String, String> headers,
      String finalUrl,
      String body,
    ) {
      recorder.capture(
        status: status,
        headers: headers,
        finalUrl: finalUrl,
        body: body,
        note: 'bookmarks page 1',
      );
    }

    // Attach to the reader that is already in use, so the shared one-at-a-time
    // queue still holds and no second reader is made.
    Ao3Client? client;
    WebViewPageSource? browser;
    void Function(int, Map<String, String>, String, String)? oldClientHook;
    void Function(int, Map<String, String>, String, String)? oldBrowserHook;
    final Ao3PageSource reader = source;
    if (reader is Ao3Client) {
      client = reader;
      oldClientHook = reader.onResponse;
      reader.onResponse = capture;
    } else if (reader is WebViewPageSource) {
      browser = reader;
      oldBrowserHook = reader.onAnswer;
      reader.onAnswer = capture;
    } else {
      return const Ao3SampleOutcome(
        problem: 'This build cannot save an AO3 sample.',
      );
    }

    final String name = username?.trim() ?? '';
    if (name.isEmpty) {
      return const Ao3SampleOutcome(
        problem: 'The app does not know your AO3 user name. Sign in to AO3 '
            'again.',
      );
    }

    String? problem;
    try {
      await reader.page(Ao3Urls.bookmarkPage(name, 1));
    } on Ao3RateLimited catch (error) {
      // The sample is already captured; the status says the rest.
      problem = error.message ?? 'AO3 asked the app to try again later.';
    } on Ao3NeedsSignIn catch (error) {
      problem = error.message ?? 'AO3 asked for a sign-in.';
    } on Ao3NotFound {
      problem = 'AO3 did not show the bookmarks page.';
    } on Ao3NetworkError catch (error) {
      problem = error.message;
    } on Ao3RequestCancelled {
      problem = 'The request was stopped before it was sent.';
    } on Object catch (error) {
      problem = 'The request did not finish: $error';
    } finally {
      if (client != null) {
        client.onResponse = oldClientHook;
      }
      if (browser != null) {
        browser.onAnswer = oldBrowserHook;
      }
    }

    final Ao3Sample? sample = recorder.last;
    if (sample == null) {
      return Ao3SampleOutcome(
        problem: problem ?? 'AO3 did not answer, so there is no sample.',
      );
    }
    try {
      final File file = await recorder.save(name: 'bookmarks-${_stamp()}');
      return Ao3SampleOutcome(sample: sample, file: file, problem: problem);
    } on Object catch (error) {
      return Ao3SampleOutcome(
        sample: sample,
        problem: 'The sample was read but not saved: $error',
      );
    }
  }

  static String _stamp() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  /// Makes the sample folder inside the app folder. Kept here so the screen and
  /// a test use the same place.
  static Directory folderIn(String rootFolder) =>
      Directory(p.join(rootFolder, 'ao3-samples'));
}
