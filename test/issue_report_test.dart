import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/cloud/drive_api.dart';
import 'package:openstrap_edge/cloud/issue_report.dart';

class _Drive extends DriveApi {
  _Drive() : super('unused');

  final writes = <String>[];
  final files = <String, ({DriveFile meta, List<int> bytes, String type})>{};
  bool shared = false;
  bool failIndex = false;
  void Function()? afterPhoto;

  @override
  Future<String> folder() async => 'root';

  @override
  Future<String> childFolder(String name, String parent) async {
    expect(name, kIssueReportsFolder);
    expect(parent, 'root');
    return 'issue-folder';
  }

  @override
  Future<bool> isOwnerOnly(String id) async => id == 'root' || !shared;

  @override
  Future<DriveFile?> find(
    String name, {
    String? parent,
    bool folder = false,
  }) async {
    expect(parent, 'issue-folder');
    return files[name]?.meta;
  }

  @override
  Future<DriveFile> upload(
    File src,
    String parent, {
    String? existingId,
    String name = kDriveFileName,
    String contentType = 'application/octet-stream',
    Map<String, String>? appProperties,
  }) async {
    expect(parent, 'issue-folder');
    if (contentType == 'application/json' && failIndex) {
      throw const SocketException('interrupted');
    }
    final bytes = await src.readAsBytes();
    writes.add(contentType);
    final meta = DriveFile(
      'file-${files.length + 1}',
      DateTime.utc(2026),
      bytes.length,
    );
    files[name] = (meta: meta, bytes: bytes, type: contentType);
    if (contentType == 'image/png') afterPhoto?.call();
    return meta;
  }
}

void main() {
  late Directory temp;
  late _Drive api;
  const id = '12345678-1234-1234-1234-123456789abc';
  final photo = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('koop-issue-test-');
    api = _Drive();
  });
  tearDown(() async {
    api.close();
    await temp.delete(recursive: true);
  });

  Future<Uri> send({
    Uint8List? image,
    bool Function()? allowed,
    String text = ' Workout ends late ',
  }) => publishIssueReport(
    api: api,
    temporaryDirectory: temp,
    id: id,
    description: text,
    photoPng: image,
    appVersion: '0.10.89',
    buildNumber: '89',
    algorithmVersion: 130,
    canUpload: allowed ?? () => true,
    now: DateTime.utc(2026, 11, 28),
  );

  test(
    'retry publishes one photo and one readable report, in that order',
    () async {
      api.failIndex = true;
      await expectLater(send(image: photo), throwsA(isA<SocketException>()));
      expect(api.writes, ['image/png']);
      expect(await temp.list().isEmpty, isTrue);

      api.failIndex = false;
      final link = await send(image: photo);
      expect(await send(image: photo), link);
      expect(api.writes, ['image/png', 'application/json']);
      final stored =
          jsonDecode(utf8.decode(api.files['koop-issue-$id.json']!.bytes))
              as Map;
      expect(link.host, 'drive.google.com');
      expect(stored['description'], 'Workout ends late');
      expect(stored['build_number'], '89');
      expect(stored['photo']['file_id'], 'file-1');
      expect(stored['photo']['sha256'], sha256.convert(photo).toString());
    },
  );

  test('a report can be saved without a photo', () async {
    await send();
    expect(api.writes, ['application/json']);
    expect(
      jsonDecode(utf8.decode(api.files.values.single.bytes)),
      isNot(contains('photo')),
    );
  });

  test('shared folders and unsendable drafts upload nothing', () async {
    api.shared = true;
    await expectLater(send(image: photo), throwsA(isA<IssueReportException>()));
    api.shared = false;
    await expectLater(send(text: '   '), throwsA(isA<IssueReportException>()));
    await expectLater(
      send(allowed: () => false),
      throwsA(isA<IssueReportException>()),
    );
    expect(api.writes, isEmpty);
  });

  test('account change during upload prevents publishing the report', () async {
    var allowed = true;
    api.afterPhoto = () => allowed = false;
    await expectLater(
      send(image: photo, allowed: () => allowed),
      throwsA(isA<IssueReportException>()),
    );
    expect(api.writes, ['image/png']);
    expect(await temp.list().isEmpty, isTrue);
  });
}
