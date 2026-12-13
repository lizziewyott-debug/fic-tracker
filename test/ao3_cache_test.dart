/// Pages already read are not asked for again.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/ao3_client.dart';
import 'package:fic_tracker/core/ao3/fetch/ao3_page_cache.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

String _read(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

void main() {
  final Uri bookmarks = Uri.parse(
    'https://archiveofourown.org/users/me/bookmarks?page=1',
  );

  test('a saved page is used again while it is fresh', () {
    DateTime now = DateTime(2026, 12, 13, 12);
    final Ao3PageCache cache = Ao3PageCache(
      ttl: const Duration(minutes: 10),
      clock: () => now,
    );

    cache.put(bookmarks, '<html>first</html>');
    expect(cache.get(bookmarks), '<html>first</html>');

    now = now.add(const Duration(minutes: 11));
    expect(cache.get(bookmarks), isNull, reason: 'the page is too old');
  });

  test('the oldest page goes when the cache is full', () {
    final Ao3PageCache cache = Ao3PageCache(maxEntries: 2);
    cache.put(Uri.parse('https://archiveofourown.org/a'), 'a');
    cache.put(Uri.parse('https://archiveofourown.org/b'), 'b');
    cache.put(Uri.parse('https://archiveofourown.org/c'), 'c');
    expect(cache.length, 2);
    expect(cache.get(Uri.parse('https://archiveofourown.org/a')), isNull);
  });

  test('a reader asks once, then uses its saved page', () async {
    int requests = 0;
    final Ao3Client client = Ao3Client(
      session: () async => null,
      gate: RequestGate(minimumGap: Duration.zero),
      httpClient: MockClient((http.Request request) async {
        requests++;
        return http.Response(_read('success.html'), 200);
      }),
    );

    await client.page(bookmarks);
    await client.page(bookmarks);
    expect(requests, 1);

    client.clearCache();
    await client.page(bookmarks);
    expect(requests, 2, reason: 'a manual check wants a fresh page');
  });

  test('a challenge is never saved, so the next read sees it again', () async {
    int requests = 0;
    final Ao3Client client = Ao3Client(
      session: () async => null,
      gate: RequestGate(
        minimumGap: Duration.zero,
        sleep: (Duration _) async {},
      ),
      httpClient: MockClient((http.Request request) async {
        requests++;
        return http.Response(_read('challenge.html'), 200);
      }),
    );

    await expectLater(
      client.page(bookmarks),
      throwsA(isA<Ao3Challenge>()),
    );
    await expectLater(
      client.page(bookmarks),
      throwsA(isA<Ao3Challenge>()),
    );
    expect(requests, 2);
  });
}
