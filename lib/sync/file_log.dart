// Simple append-only file logger for field debugging.
//
// Writes to the app's external files dir on Android so it can be pulled with a
// plain `adb pull` (no run-as needed):
//   /storage/emulated/0/Android/data/wtf.openstrap.openstrap_edge/files/openstrap_sync.log
//
// Bounded: rotates to a single .1 sibling at [_maxBytes] so a 24/7 headless
// process can't grow it without limit, and appends WITHOUT a per-line fsync —
// AppState routes every log line here, so `flush: true` was a full
// open→write→fsync→close flash cycle per line, around the clock. The page
// cache still lands the line on process crash; only a hard power loss can drop
// the last few lines of a diagnostics log, which is an acceptable trade.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

class FileLog {
  static File? _file;
  static bool _init = false;

  static const int _maxBytes = 2 * 1024 * 1024;
  // ponytail: the size check stats the file only once every 128 writes, so the
  // log can overshoot _maxBytes by a burst's worth of lines before rotating.
  static const int _sizeCheckEvery = 128;
  static int _writesSinceCheck = 0;

  static Future<void> _ensure() async {
    if (_init) return;
    _init = true;
    // Android's external files dir first (adb-pullable); everywhere else the
    // app's documents dir. `getExternalStorageDirectory` THROWS on iOS rather
    // than returning null, and inside one try that throw left the iPhone with
    // no log file at all — so nothing ever reached Koop Cloud's log either.
    Directory? dir;
    try {
      if (Platform.isAndroid) dir = await getExternalStorageDirectory();
    } catch (_) {}
    try {
      dir ??= await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/openstrap_sync.log');
    } catch (_) {
      _file = null;
    }
  }

  static Future<void> write(String line) async {
    await _ensure();
    final f = _file;
    if (f == null) return;
    try {
      if (_writesSinceCheck++ % _sizeCheckEvery == 0) {
        await _rotateIfNeeded(f);
      }
      await f.writeAsString('$line\n', mode: FileMode.append);
    } catch (_) {}
  }

  /// One-file rotation: current → .1 (replacing any previous .1), and the next
  /// append recreates the live file. Keeps at most ~2×[_maxBytes] on disk.
  static Future<void> _rotateIfNeeded(File f) async {
    try {
      if (!await f.exists() || await f.length() < _maxBytes) return;
      final old = File('${f.path}.1');
      if (await old.exists()) await old.delete();
      await f.rename('${f.path}.1');
    } catch (_) {}
  }

  static Future<String?> path() async {
    await _ensure();
    return _file?.path;
  }

  /// Newest bytes of the current log, prefixed with the rotated log's tail if
  /// needed. Seek to each tail so a Cloud backup never reads the full logs.
  static Future<Uint8List> readTail(String path, int maxBytes) async {
    RangeError.checkNotNegative(maxBytes, 'maxBytes');

    Future<Uint8List> lastBytes(File file, int count) async {
      if (count == 0 || !await file.exists()) return Uint8List(0);
      final reader = await file.open();
      try {
        final end = await reader.length();
        final length = math.min(end, count);
        await reader.setPosition(end - length);
        return await reader.read(length);
      } finally {
        await reader.close();
      }
    }

    final current = await lastBytes(File(path), maxBytes);
    if (current.length == maxBytes) return current;
    final rotated = await lastBytes(File('$path.1'), maxBytes - current.length);
    return Uint8List(rotated.length + current.length)
      ..setAll(0, rotated)
      ..setAll(rotated.length, current);
  }

  static Future<void> clear() async {
    await _ensure();
    try {
      await _file?.writeAsString('');
      final f = _file;
      if (f != null) {
        final old = File('${f.path}.1');
        if (await old.exists()) await old.delete();
      }
    } catch (_) {}
  }
}
