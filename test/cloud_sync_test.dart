// Koop Cloud: when a pass is due, when the Drive copy counts as new, and the
// Drive REST calls against a fake server — upload replaces rather than piles
// up, and a download that fails leaves no file behind to decrypt.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/cloud/cloud_sync.dart';
import 'package:openstrap_edge/cloud/drive_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('runSendInBackground', () {
    test('off: does nothing', () async {
      SharedPreferences.setMockInitialValues({});
      await CloudSync.instance.runSendInBackground();
      expect(CloudSync.instance.busy, isFalse);
      expect(CloudSync.instance.lastError, isNull);
    });
    test('a receiving phone does not upload', () async {
      SharedPreferences.setMockInitialValues(
          {kCloudOnKey: true, kCloudRoleKey: 'receive'});
      await CloudSync.instance.runSendInBackground();
      expect(CloudSync.instance.lastError, isNull);
    });
  });

  test('no role until the person picks one: a new phone never sends', () {
    expect(CloudRole.fromName(''), isNull);
    expect(CloudRole.fromName(null), isNull);
    expect(CloudRole.fromName('send'), CloudRole.send);
    expect(CloudRole.fromName('receive'), CloudRole.receive);
  });

  final now = DateTime(2026, 10, 3, 12);

  group('cloudDue', () {
    test('never run: due either way', () {
      expect(cloudDue(CloudRole.send, now), isTrue);
      expect(cloudDue(CloudRole.receive, now), isTrue);
    });

    test('send uploads after new data, two minutes apart', () {
      final minAgo = now.subtract(const Duration(minutes: 1));
      final fiveAgo = now.subtract(const Duration(minutes: 5));
      // New data, but an upload went out a minute ago: wait (bursts batch).
      expect(cloudDue(CloudRole.send, now, lastUp: minAgo, dirty: true), isFalse);
      // New data and the gap has passed: upload now.
      expect(cloudDue(CloudRole.send, now, lastUp: fiveAgo, dirty: true), isTrue);
      // Nothing new: no upload just because time passed...
      expect(cloudDue(CloudRole.send, now, lastUp: fiveAgo), isFalse);
      // ...except the once-a-day safety copy.
      expect(
          cloudDue(CloudRole.send, now,
              lastUp: now.subtract(const Duration(hours: 24))),
          isTrue);
    });

    test('receive checks every two minutes', () {
      expect(
          cloudDue(CloudRole.receive, now,
              lastCheck: now.subtract(const Duration(minutes: 1))),
          isFalse);
      expect(
          cloudDue(CloudRole.receive, now,
              lastCheck: now.subtract(const Duration(minutes: 3))),
          isTrue);
    });
  });

  test('cloudAgo says it the way WHOOP does', () {
    expect(cloudAgo(null, now), 'Not synced yet');
    expect(cloudAgo(now.subtract(const Duration(seconds: 20)), now), 'Synced just now');
    expect(cloudAgo(now.subtract(const Duration(minutes: 3)), now), 'Synced 3 min ago');
    expect(cloudAgo(now.subtract(const Duration(hours: 5)), now), 'Synced 5 h ago');
    expect(cloudAgo(now.subtract(const Duration(days: 2)), now), 'Synced 2 d ago');
  });

  group('cloudRemoteNewer', () {
    final t = DateTime.utc(2026, 10, 3, 8);
    test('nothing seen yet: new', () {
      expect(cloudRemoteNewer(t, null), isTrue);
      expect(cloudRemoteNewer(t, 'garbage'), isTrue);
    });
    test('same copy is not new; a later one is', () {
      expect(cloudRemoteNewer(t, t.toIso8601String()), isFalse);
      expect(
          cloudRemoteNewer(t.add(const Duration(seconds: 1)), t.toIso8601String()),
          isTrue);
    });
  });

  group('DriveApi', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('cloud'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('find sends the token and parses the newest file', () async {
      final api = DriveApi('tok', client: MockClient((r) async {
        expect(r.headers['Authorization'], 'Bearer tok');
        expect(r.url.queryParameters['q'], contains("name = 'koop-cloud.kbak'"));
        expect(r.url.queryParameters['q'], contains("'F' in parents"));
        return http.Response(
            jsonEncode({
              'files': [
                {'id': 'a', 'modifiedTime': '2026-10-03T08:00:00.000Z', 'size': '42'}
              ]
            }),
            200);
      }));
      final f = await api.find(kDriveFileName, parent: 'F');
      expect(f!.id, 'a');
      expect(f.size, 42);
      expect(f.modified, DateTime.utc(2026, 10, 3, 8));
    });

    test('find: nothing there is null, an error throws with the status', () async {
      final empty = DriveApi('t',
          client: MockClient((_) async => http.Response('{"files":[]}', 200)));
      expect(await empty.find('x'), isNull);
      final denied = DriveApi('t',
          client: MockClient((_) async => http.Response('nope', 401)));
      await expectLater(
          denied.find('x'),
          throwsA(isA<DriveException>()
              .having((e) => e.unauthorized, 'unauthorized', isTrue)));
    });

    test('folder is reused when present, created when not', () async {
      var posted = 0;
      final api = DriveApi('t', client: MockClient((r) async {
        if (r.method == 'GET') return http.Response('{"files":[]}', 200);
        posted++;
        expect(jsonDecode(r.body)['name'], kDriveFolderName);
        return http.Response('{"id":"new"}', 200);
      }));
      expect(await api.folder(), 'new');
      expect(posted, 1);
    });

    test('upload over an existing copy PATCHes it, streaming the bytes', () async {
      final src = File('${tmp.path}/x.kbak')..writeAsBytesSync(List.filled(1000, 7));
      final methods = <String>[];
      List<int>? body;
      final api = DriveApi('t', client: MockClient.streaming((r, s) async {
        methods.add(r.method);
        final bytes = await s.toBytes();
        if (r.method == 'PATCH') {
          expect(r.url.path, endsWith('/files/old'));
          expect(r.headers['X-Upload-Content-Length'], '1000');
          return http.StreamedResponse(const Stream.empty(), 200,
              headers: {'location': 'https://upload.example/session'});
        }
        body = bytes;
        return http.StreamedResponse(
            Stream.value(utf8.encode(
                '{"id":"old","modifiedTime":"2026-10-03T09:00:00Z","size":"1000"}')),
            200);
      }));
      final up = await api.upload(src, 'F', existingId: 'old');
      expect(methods, ['PATCH', 'PUT']);
      expect(body, hasLength(1000));
      expect(up.id, 'old');
    });

    test('upload reports a rejected connection before the body is read', () async {
      final src = File('${tmp.path}/early-failure.kbak')
        ..writeAsBytesSync(List.filled(1000, 7));
      final failure = http.ClientException('Connection closed');
      final api = DriveApi('t', client: MockClient.streaming((r, body) async {
        if (r.method == 'PUT') throw failure;
        await body.drain<void>();
        return http.StreamedResponse(const Stream.empty(), 200,
            headers: {'location': 'https://upload.example/session'});
      }));
      addTearDown(api.close);
      await expectLater(
        api.upload(src, 'F').timeout(const Duration(seconds: 2)),
        throwsA(same(failure)),
      );
    });

    test('an interrupted upload sends only the bytes Drive still needs', () async {
      final bytes = List.generate(16, (i) => i);
      final src = File('${tmp.path}/resume.kbak')..writeAsBytesSync(bytes);
      var requests = 0;
      final api = DriveApi('t', client: MockClient((r) async {
        switch (++requests) {
          case 1:
            expect(r.method, 'PATCH');
            return http.Response('', 200,
                headers: {'location': 'https://upload.example/session'});
          case 2:
            expect(r.bodyBytes, bytes);
            return http.Response('', 503);
          case 3:
            expect(r.method, 'PUT');
            expect(r.headers['content-range'], 'bytes */16');
            expect(r.bodyBytes, isEmpty);
            return http.Response('', 308, headers: {'range': 'bytes=0-11'});
          case 4:
            expect(r.headers['content-range'], 'bytes 12-15/16');
            expect(r.bodyBytes, bytes.sublist(12));
            return http.Response(
              '{"id":"old","modifiedTime":"2026-10-03T09:00:00Z","size":"16"}',
              200,
            );
          default:
            fail('opened another upload or resent accepted bytes');
        }
      }));
      addTearDown(api.close);
      expect((await api.upload(src, 'F', existingId: 'old')).id, 'old');
      expect(requests, 4);
    });

    test('a lost final response does not upload an already saved copy again', () async {
      final src = File('${tmp.path}/saved.kbak')..writeAsBytesSync([1]);
      var requests = 0;
      final api = DriveApi('t', client: MockClient((r) async {
        switch (++requests) {
          case 1:
            expect(r.method, 'POST');
            return http.Response('', 200,
                headers: {'location': 'https://upload.example/session'});
          case 2:
            expect(r.bodyBytes, [1]);
            throw const SocketException('Response lost');
          case 3:
            expect(r.headers['content-range'], 'bytes */1');
            expect(r.bodyBytes, isEmpty);
            return http.Response(
              '{"id":"saved","modifiedTime":"2026-10-03T09:00:00Z","size":"1"}',
              201,
            );
          default:
            fail('re-uploaded a committed backup');
        }
      }));
      addTearDown(api.close);
      expect((await api.upload(src, 'F')).id, 'saved');
      expect(requests, 3);
    });

    test('an expired upload session can retry on the next Cloud pass', () async {
      final src = File('${tmp.path}/expired.kbak')..writeAsBytesSync([1]);
      var requests = 0;
      final api = DriveApi('t', client: MockClient((r) async {
        switch (++requests) {
          case 1:
            return http.Response('', 200,
                headers: {'location': 'https://upload.example/session'});
          case 2:
            return http.Response('', 503);
          case 3:
            expect(r.headers['content-range'], 'bytes */1');
            return http.Response('', 404);
          default:
            fail('started a new session before checking the remote copy');
        }
      }));
      addTearDown(api.close);
      await expectLater(api.upload(src, 'F'), throwsA(isA<DriveException>()
          .having((error) => error.status, 'status', 404)
          .having((error) => error.retryable, 'retryable', true)));
      expect(requests, 3);
    });

    test('findAll lists every WHOOP export in the folder, oldest first', () async {
      final api = DriveApi('t', client: MockClient((r) async {
        expect(r.url.queryParameters['q'], contains("name = 'whoop-import.kbak'"));
        expect(r.url.queryParameters['q'], contains("'F' in parents"));
        expect(r.url.queryParameters['orderBy'], 'modifiedTime');
        return http.Response(
            jsonEncode({
              'files': [
                {'id': 'a', 'modifiedTime': '2026-10-03T08:00:00Z'},
                {'id': 'b', 'modifiedTime': '2026-10-04T08:00:00Z'},
              ]
            }),
            200);
      }));
      final fs = await api.findAll(kDriveWhoopFileName, parent: 'F');
      expect(fs.map((f) => f.id), ['a', 'b']);
    });

    test('trash moves the file to the bin, it does not delete it', () async {
      late http.Request seen;
      final api = DriveApi('t', client: MockClient((r) async {
        seen = r;
        return http.Response('{}', 200);
      }));
      await api.trash('x');
      expect(seen.method, 'PATCH');
      expect(seen.url.path, endsWith('/files/x'));
      expect(jsonDecode(seen.body), {'trashed': true});
    });

    test('a failed download leaves no file behind', () async {
      final dest = File('${tmp.path}/out');
      final api = DriveApi('t', client: MockClient((_) async => http.Response('gone', 404)));
      await expectLater(api.download('id', dest), throwsA(isA<DriveException>()));
      expect(dest.existsSync(), isFalse);
      expect(File('${dest.path}.part').existsSync(), isFalse);
    });

    test('a download lands whole under its own name', () async {
      final dest = File('${tmp.path}/out');
      final api = DriveApi('t',
          client: MockClient((_) async => http.Response.bytes([1, 2, 3], 200)));
      await api.download('id', dest);
      expect(dest.readAsBytesSync(), [1, 2, 3]);
    });
  });
}

