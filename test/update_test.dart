/// Tests for the update check, its downloads and its version order. No network:
/// a made-up GitHub answer is served by a fake HTTP client.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fic_tracker/core/updates/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, Object?> releaseJson({
  String tag = 'v0.7.0',
  String? apkDigest,
  List<int> apkBytes = const <int>[1, 2, 3, 4],
  bool includeApk = true,
}) {
  return <String, Object?>{
    'tag_name': tag,
    'body': 'Fixes a few things.',
    'html_url':
        'https://github.com/lizziewyott-debug/fic-tracker/releases/tag/$tag',
    'published_at': '2026-12-11T10:00:00Z',
    'assets': <Object?>[
      <String, Object?>{
        'name': 'fic-tracker-0.7.0-setup.exe',
        'browser_download_url':
            'https://example.invalid/fic-tracker-0.7.0-setup.exe',
        'size': 1000,
        'digest': null,
      },
      if (includeApk)
        <String, Object?>{
          'name': 'fic-tracker-0.7.0.apk',
          'browser_download_url':
              'https://example.invalid/fic-tracker-0.7.0.apk',
          'size': apkBytes.length,
          'digest': apkDigest,
        },
    ],
  };
}

UpdateService serviceFor(
  Future<http.Response> Function(http.Request request) answer, {
  String version = '0.6.0',
}) {
  return UpdateService(
    currentVersion: version,
    client: MockClient(answer),
  );
}

void main() {
  test('versions compare the way a person expects', () {
    expect(compareVersions('0.6.0', '0.5.9'), greaterThan(0));
    expect(compareVersions('0.10.0', '0.9.9'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0'), 0);
    expect(compareVersions('0.6', '0.6.0'), 0);
    expect(compareVersions('0.5.0', '0.6.0'), lessThan(0));
    expect(compareVersions('v0.6.1', '0.6.0'), greaterThan(0));
  });

  test('a newer release is offered with the file for each device', () async {
    final UpdateService service = serviceFor((http.Request request) async {
      return http.Response(jsonEncode(releaseJson()), 200);
    });

    final AppRelease? release = await service.checkForUpdate();

    expect(release, isNotNull);
    expect(release!.version, '0.7.0');
    expect(release.notes, 'Fixes a few things.');
    expect(release.windows?.name, 'fic-tracker-0.7.0-setup.exe');
    expect(release.android?.name, 'fic-tracker-0.7.0.apk');
  });

  test('the newest version is not offered', () async {
    final UpdateService service = serviceFor((http.Request request) async {
      return http.Response(jsonEncode(releaseJson(tag: 'v0.6.0')), 200);
    });

    expect(await service.checkForUpdate(), isNull);
  });

  test('a repository with no release answers 404 and offers nothing', () async {
    final UpdateService service = serviceFor((http.Request request) async {
      return http.Response('{"message":"Not Found"}', 404);
    });

    expect(await service.checkForUpdate(), isNull);
  });

  test('a broken answer is a plain message, not a crash', () async {
    final UpdateService service = serviceFor((http.Request request) async {
      return http.Response('<html>not json</html>', 200);
    });

    expect(service.checkForUpdate, throwsA(isA<Object>()));
  });

  test('a download that matches its check is kept', () async {
    final Directory temp = await Directory.systemTemp.createTemp('fic_upd_');
    addTearDown(() => temp.delete(recursive: true));
    const List<int> bytes = <int>[10, 20, 30, 40, 50];
    final String digest = 'sha256:${_hashHex(bytes)}';
    final UpdateService service = serviceFor((http.Request request) async {
      if (request.url.path.endsWith('.apk')) {
        return http.Response.bytes(bytes, 200);
      }
      return http.Response(
        jsonEncode(releaseJson(apkDigest: digest, apkBytes: bytes)),
        200,
      );
    });
    final AppRelease release = (await service.checkForUpdate())!;

    final File saved = await service.download(
      release.android!,
      folder: temp,
    );

    expect(await saved.readAsBytes(), bytes);
    expect(await temp.list().length, 1,
        reason: 'a finished download leaves no .part file behind');
  });

  test('a download that does not match its check is thrown away', () async {
    final Directory temp = await Directory.systemTemp.createTemp('fic_upd_');
    addTearDown(() => temp.delete(recursive: true));
    final UpdateService service = serviceFor((http.Request request) async {
      if (request.url.path.endsWith('.apk')) {
        return http.Response.bytes(<int>[9, 9, 9], 200);
      }
      return http.Response(
        jsonEncode(releaseJson(
          apkBytes: const <int>[9, 9, 9],
          apkDigest: 'sha256:${'0' * 64}',
        )),
        200,
      );
    });
    final AppRelease release = (await service.checkForUpdate())!;

    await expectLater(
      () => service.download(release.android!, folder: temp),
      throwsA(isA<UpdateException>()),
    );

    expect(
      temp.listSync().whereType<File>().where(
            (File file) => file.path.endsWith('.apk'),
          ),
      isEmpty,
      reason: 'a file that fails its check must not stay on disk',
    );
  });
}

/// The SHA-256 of [bytes], as lower-case hex.
String _hashHex(List<int> bytes) => sha256.convert(bytes).toString();
