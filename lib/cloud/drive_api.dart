// drive_api.dart — the four Google Drive calls Koop Cloud needs, over REST.
//
// WHY NOT `googleapis`: four endpoints do not justify a generated client the
// size of the whole Drive surface, and plain `http` takes an injected client,
// which is what makes every call below testable without a network.
//
// SCOPE is `drive.file`: the app sees only files IT created, never the rest of
// the person's Drive. Everything lives in one visible folder, "Koop", so the
// person can see the backup, download it, or delete it from Drive themselves.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const kDriveScope = 'https://www.googleapis.com/auth/drive.file';
const kDriveFolderName = 'Koop';
const kDriveFileName = 'koop-cloud.kbak';

/// The phone's diagnostics log (its latest part), locked with the same
/// passphrase, so a problem on the phone can be read from the dashboard.
const kDriveLogName = 'koop-log.kbak';

/// A WHOOP export the web dashboard sent, locked with the Koop Cloud
/// passphrase. The sending phone imports and bins it (CloudSync).
const kDriveWhoopFileName = 'whoop-import.kbak';

/// Every call is bounded: with no limit, a stalled link (a captive Wi-Fi
/// portal, a VPN dropping packets) never returned, and CloudSync's busy flag
/// stayed set until the app was killed. A [TimeoutException] fails the pass
/// like any network error, and the next one retries.
const kDriveCallTimeout = Duration(seconds: 30);

/// The whole-database upload: generous, since it can be tens of MB on a
/// slow mobile link.
const kDriveTransferTimeout = Duration(minutes: 10);

/// A download stalled this long between chunks is dead.
const kDriveIdleTimeout = Duration(seconds: 60);

const _api = 'https://www.googleapis.com/drive/v3/files';
const _upload = 'https://www.googleapis.com/upload/drive/v3/files';
const _folderMime = 'application/vnd.google-apps.folder';

/// One file as Drive reports it. [modified] is Drive's clock, not ours — the
/// receiving phone compares it only against values Drive itself handed out.
class DriveFile {
  final String id;
  final DateTime modified;
  final int? size;
  const DriveFile(this.id, this.modified, this.size);
}

class DriveException implements Exception {
  final int status;
  final String body;
  final bool incompleteUpload;
  const DriveException(this.status, this.body, {this.incompleteUpload = false});

  /// 401: the token is stale or was revoked — sign in again, not retry.
  bool get unauthorized => status == 401;

  bool get retryable => incompleteUpload || status == 429 ||
      (status >= 500 && status < 600);

  @override
  String toString() => 'Google Drive error $status: $body';
}

class _FileUploadRequest extends http.BaseRequest {
  final File file;
  final int? offset;

  _FileUploadRequest(Uri url, this.file, int length, {this.offset})
      : super('PUT', url) {
    final start = offset ?? 0;
    contentLength = length - start;
    if (offset != null && length > 0) {
      headers['Content-Range'] = 'bytes $start-${length - 1}/$length';
    }
  }

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(file.openRead(offset));
  }
}

class DriveApi {
  final http.Client _c;
  final String _token;
  DriveApi(this._token, {http.Client? client}) : _c = client ?? http.Client();

  void close() => _c.close();

  Map<String, String> get _auth => {'Authorization': 'Bearer $_token'};

  void _check(http.BaseResponse r, String body) {
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw DriveException(r.statusCode, body);
    }
  }

  /// The newest non-trashed item called [name] (in [parent] when given).
  /// Names are matched exactly; a quote in a name is escaped for the query.
  Future<DriveFile?> find(String name, {String? parent, bool folder = false}) async {
    final q = [
      "name = '${name.replaceAll("'", r"\'")}'",
      'trashed = false',
      if (folder) "mimeType = '$_folderMime'",
      if (parent != null) "'$parent' in parents",
    ].join(' and ');
    final uri = Uri.parse(_api).replace(queryParameters: {
      'q': q,
      'spaces': 'drive',
      'orderBy': 'modifiedTime desc',
      'pageSize': '1',
      'fields': 'files(id,modifiedTime,size)',
    });
    final r = await _c.get(uri, headers: _auth).timeout(kDriveCallTimeout);
    _check(r, r.body);
    final files = (jsonDecode(r.body) as Map)['files'] as List? ?? const [];
    if (files.isEmpty) return null;
    final f = files.first as Map;
    return DriveFile(
      f['id'] as String,
      DateTime.parse(f['modifiedTime'] as String),
      int.tryParse('${f['size']}'),
    );
  }

  /// Every non-trashed item called [name] in [parent], oldest first (the
  /// dashboard may have sent more than one WHOOP export before a pickup).
  Future<List<DriveFile>> findAll(String name, {required String parent}) async {
    final uri = Uri.parse(_api).replace(queryParameters: {
      'q': "name = '${name.replaceAll("'", r"\'")}' and trashed = false and "
          "'$parent' in parents",
      'spaces': 'drive',
      'orderBy': 'modifiedTime',
      'pageSize': '20',
      'fields': 'files(id,modifiedTime,size)',
    });
    final r = await _c.get(uri, headers: _auth).timeout(kDriveCallTimeout);
    _check(r, r.body);
    return [
      for (final f in ((jsonDecode(r.body) as Map)['files'] as List? ?? const []))
        DriveFile(
          (f as Map)['id'] as String,
          DateTime.parse(f['modifiedTime'] as String),
          int.tryParse('${f['size']}'),
        ),
    ];
  }

  /// Move file [id] to the Drive bin: recoverable there for 30 days, so a
  /// file handled by mistake is never gone outright.
  Future<void> trash(String id) async {
    final r = await _c
        .patch(
          Uri.parse('$_api/$id'),
          headers: {..._auth, 'Content-Type': 'application/json'},
          body: jsonEncode({'trashed': true}),
        )
        .timeout(kDriveCallTimeout);
    _check(r, r.body);
  }

  /// The "Koop" folder's id, created on first use.
  Future<String> folder() async {
    final found = await find(kDriveFolderName, folder: true);
    if (found != null) return found.id;
    final r = await _c
        .post(
          Uri.parse('$_api?fields=id'),
          headers: {..._auth, 'Content-Type': 'application/json'},
          body: jsonEncode({'name': kDriveFolderName, 'mimeType': _folderMime}),
        )
        .timeout(kDriveCallTimeout);
    _check(r, r.body);
    return (jsonDecode(r.body) as Map)['id'] as String;
  }

  /// A private child folder. Inherits the parent's existing permissions; this
  /// does not create links, change sharing, or request broader Drive access.
  Future<String> childFolder(String name, String parent) async {
    final found = await find(name, parent: parent, folder: true);
    if (found != null) return found.id;
    final r = await _c.post(Uri.parse('$_api?fields=id'),
        headers: {..._auth, 'Content-Type': 'application/json'},
        body: jsonEncode({'name': name, 'mimeType': _folderMime, 'parents': [parent]}))
        .timeout(kDriveCallTimeout);
    _check(r, r.body);
    return (jsonDecode(r.body) as Map)['id'] as String;
  }

  /// Readable diagnostics must not inherit public/team sharing from a folder
  /// the owner previously shared for encrypted backups. Never change its ACL.
  Future<bool> isOwnerOnly(String id) async {
    final uri = Uri.parse('$_api/$id').replace(queryParameters: {
      'fields': 'ownedByMe,shared,permissions(type,role)',
    });
    final r = await _c.get(uri, headers: _auth).timeout(kDriveCallTimeout);
    _check(r, r.body);
    final f = jsonDecode(r.body) as Map;
    final permissions = f['permissions'];
    return f['ownedByMe'] == true && f['shared'] != true &&
        permissions is List && permissions.isNotEmpty &&
        permissions.every((p) => p['type'] == 'user' && p['role'] == 'owner');
  }

  /// Only this app's explicitly tagged diagnostic files, never arbitrary files
  /// placed in the folder. Complete pagination is required before cleanup.
  Future<Map<String, DriveFile>> diagnosticFiles(String parent) async {
    final out = <String, DriveFile>{};
    String? page;
    do {
      final uri = Uri.parse(_api).replace(queryParameters: {
        'q': "'$parent' in parents and trashed = false and "
            "appProperties has { key='koop_support' and value='v1' }",
        'fields': 'nextPageToken,files(id,name,modifiedTime,size)',
        'pageSize': '1000', 'orderBy': 'modifiedTime desc',
        'pageToken': ?page,
      });
      final r = await _c.get(uri, headers: _auth).timeout(kDriveCallTimeout);
      _check(r, r.body);
      final body = jsonDecode(r.body) as Map;
      for (final f in (body['files'] as List? ?? const [])) {
        out.putIfAbsent(f['name'] as String, () => DriveFile(f['id'] as String,
            DateTime.parse(f['modifiedTime'] as String), int.tryParse('${f['size']}')));
      }
      page = body['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  /// Upload [src] as [kDriveFileName] in [parent], REPLACING the existing copy
  /// when there is one ([existingId]) — so the folder holds one backup, not a
  /// pile. Streams from disk, then asks the same upload session which bytes
  /// landed if the connection drops. Resuming doesn't send those bytes again.
  Future<DriveFile> upload(File src, String parent,
      {String? existingId, String name = kDriveFileName,
      String contentType = 'application/octet-stream',
      Map<String, String>? appProperties}) async {
    final len = await src.length();
    final start = existingId == null
        ? http.Request('POST', Uri.parse('$_upload?uploadType=resumable&fields=id,modifiedTime,size'))
        : http.Request('PATCH', Uri.parse('$_upload/$existingId?uploadType=resumable&fields=id,modifiedTime,size'));
    start.headers.addAll({
      ..._auth,
      'Content-Type': 'application/json; charset=UTF-8',
      'X-Upload-Content-Type': contentType,
      'X-Upload-Content-Length': '$len',
    });
    start.body = jsonEncode({
      'name': name,
      'mimeType': contentType,
      'appProperties': ?appProperties,
      if (existingId == null) 'parents': [parent],
    });
    final opened = await _c.send(start)
        .then(http.Response.fromStream)
        .timeout(kDriveCallTimeout);
    _check(opened, opened.body);
    final session = opened.headers['location'];
    if (session == null) throw DriveException(opened.statusCode, 'no upload session');

    final sessionUri = Uri.parse(session);
    final elapsed = Stopwatch()..start();
    Future<http.Response> send(http.BaseRequest request, Duration limit) {
      final left = kDriveTransferTimeout - elapsed.elapsed;
      if (left <= Duration.zero) throw TimeoutException('Drive upload timed out');
      // Drive uses HTTP 308 to report progress within this upload session.
      request.followRedirects = false;
      return _c.send(request).then(http.Response.fromStream)
          .timeout(left < limit ? left : limit);
    }

    http.Response? r;
    try {
      r = await send(_FileUploadRequest(sessionUri, src, len),
          kDriveTransferTimeout);
    } catch (e) {
      // A timeout can leave the PUT in flight, so never start a second PUT
      // for that session after a local timeout. The caller handles that retry.
      if (e is! SocketException && e is! http.ClientException) rethrow;
    }
    if (r == null || (r.statusCode >= 500 && r.statusCode < 600)) {
      final probe = http.Request('PUT', sessionUri)
        ..headers['Content-Range'] = 'bytes */$len';
      r = await send(probe, kDriveCallTimeout);
    }
    if (r.statusCode == 308) {
      final range = r.headers['range'];
      final matched = RegExp(r'^bytes=0-(\d+)$').firstMatch(range ?? '');
      final end = range == null ? -1 : int.tryParse(matched?.group(1) ?? '');
      if (end == null || (range != null && end >= len - 1)) {
        throw const DriveException(308, 'Invalid accepted byte range',
            incompleteUpload: true);
      }
      r = await send(_FileUploadRequest(sessionUri, src, len, offset: end + 1),
          kDriveTransferTimeout);
    }
    if (r.statusCode == 308 || r.statusCode == 404 || r.statusCode == 410) {
      throw DriveException(r.statusCode, r.body, incompleteUpload: true);
    }
    _check(r, r.body);
    final f = jsonDecode(r.body) as Map;
    return DriveFile(
      f['id'] as String,
      DateTime.parse(f['modifiedTime'] as String),
      int.tryParse('${f['size']}'),
    );
  }

  /// Stream file [id] to [dest]. Fails rather than leaving a half file named
  /// [dest]: the caller decrypts it next, and AES-GCM would refuse a truncated
  /// file anyway — but a clear "download failed" beats a passphrase error.
  Future<void> download(String id, File dest) async {
    final req = http.Request('GET', Uri.parse('$_api/$id?alt=media'))
      ..headers.addAll(_auth);
    final r = await _c.send(req).timeout(kDriveCallTimeout);
    if (r.statusCode != 200) {
      throw DriveException(
          r.statusCode, await r.stream.bytesToString().timeout(kDriveCallTimeout));
    }
    final staging = File('${dest.path}.part');
    try {
      // Idle limit, not a total one: a slow link finishes, a dead one fails.
      await r.stream.timeout(kDriveIdleTimeout).pipe(staging.openWrite());
      await staging.rename(dest.path);
    } catch (_) {
      try {
        if (await staging.exists()) await staging.delete();
      } catch (_) {}
      rethrow;
    }
  }
}
