import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'drive_api.dart';

const kIssueReportsFolder = 'Issue reports';
const kIssueDescriptionLimit = 2000;
const kIssuePhotoBytes = 10 * 1024 * 1024;

class IssueReportException implements Exception {
  final String message;
  const IssueReportException(this.message);
}

/// Commit the readable report after its attachment is in Drive. Filename
/// lookups make a retry safe after a connection drops or an upload times out.
Future<Uri> publishIssueReport({
  required DriveApi api,
  required Directory temporaryDirectory,
  required String id,
  required String description,
  required Uint8List? photoPng,
  required String appVersion,
  required String buildNumber,
  required int algorithmVersion,
  required bool Function() canUpload,
  required DateTime now,
}) async {
  final text = description.trim();
  if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id) ||
      text.isEmpty ||
      text.length > kIssueDescriptionLimit) {
    throw const IssueReportException('Add a description before saving.');
  }
  if (photoPng != null &&
      (photoPng.isEmpty || photoPng.length > kIssuePhotoBytes)) {
    throw const IssueReportException('Choose a photo smaller than 10 MB.');
  }

  void checkAccount() {
    if (!canUpload()) {
      throw const IssueReportException(
        'The Google account changed. Reopen the report to try again.',
      );
    }
  }

  checkAccount();
  final parent = await api.folder();
  if (!await api.isOwnerOnly(parent)) {
    throw const IssueReportException(
      'Issue reports need a private Koop folder in Drive.',
    );
  }
  checkAccount();
  final folder = await api.childFolder(kIssueReportsFolder, parent);
  if (!await api.isOwnerOnly(folder)) {
    throw const IssueReportException(
      'Issue reports need an owner-only folder in Drive.',
    );
  }
  checkAccount();

  final name = 'koop-issue-$id.json';
  final existing = await api.find(name, parent: folder);
  checkAccount();
  if (existing != null) return _fileLink(existing.id);

  final work = await temporaryDirectory.createTemp('koop-issue-');
  try {
    Map<String, Object>? attachment;
    if (photoPng != null) {
      final hash = sha256.convert(photoPng).toString();
      final photoName = 'koop-issue-$id-$hash.png';
      var remote = await api.find(photoName, parent: folder);
      if (remote == null || remote.size != photoPng.length) {
        final photo = await File(
          '${work.path}/photo.png',
        ).writeAsBytes(photoPng);
        checkAccount();
        remote = await api.upload(
          photo,
          folder,
          name: photoName,
          existingId: remote?.id,
          contentType: 'image/png',
        );
      }
      attachment = {
        'name': photoName,
        'file_id': remote.id,
        'url': _fileLink(remote.id).toString(),
        'sha256': hash,
        'bytes': photoPng.length,
      };
    }

    final report = await File('${work.path}/report.json').writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'format': 'koop-issue-v1',
        'id': id,
        'created_at': now.toUtc().toIso8601String(),
        'utc_offset_seconds': now.timeZoneOffset.inSeconds,
        'app_version': appVersion,
        'build_number': buildNumber,
        'algorithm_version': algorithmVersion,
        'description': text,
        'photo': ?attachment,
      }),
    );
    checkAccount();
    final remote = await api.upload(
      report,
      folder,
      name: name,
      contentType: 'application/json',
    );
    return _fileLink(remote.id);
  } finally {
    try {
      await work.delete(recursive: true);
    } on FileSystemException {
      // A cleanup failure does not change the outcome of the Drive write.
    }
  }
}

Uri _fileLink(String id) => Uri.https('drive.google.com', '/file/d/$id/view');
