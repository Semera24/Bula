import 'dart:convert';
import 'dart:io';

/// Append-only, crash-safe JSON-lines log.
///
/// SPIKE STORAGE ONLY (BULA-102). One line = one committed record. A record
/// is committed when [append] returns: the line is written and flushed to
/// the storage device (`flushSync` = fsync). A torn last line from a crash
/// is detected on [open] and cut off, so it never counts as committed.
///
/// BULA-104 adds `SqliteHubStore`; this journal stays for the spike app.
class Journal {
  Journal._(this.path, this._raf);

  final String path;
  final RandomAccessFile _raf;

  /// Opens (or creates) the journal and returns it with all intact records.
  static (Journal, List<Map<String, Object?>>) open(String path) {
    final file = File(path);
    if (!file.existsSync()) file.createSync(recursive: true);
    final bytes = file.readAsBytesSync();
    final records = <Map<String, Object?>>[];
    var goodLength = 0;
    var start = 0;
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] != 0x0A) continue; // '\n'
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(bytes.sublist(start, i)));
      } on FormatException {
        break; // corrupt line: stop, everything after is discarded
      }
      if (decoded is! Map<String, Object?>) break;
      records.add(decoded);
      start = i + 1;
      goodLength = start;
    }
    final raf = file.openSync(mode: FileMode.append);
    if (goodLength < bytes.length) {
      // Torn or corrupt tail from a crash: never committed, remove it.
      raf.truncateSync(goodLength);
      raf.setPositionSync(goodLength);
      raf.flushSync();
    }
    return (Journal._(path, raf), records);
  }

  /// Writes one record and forces it to disk before returning.
  void append(Map<String, Object?> record) {
    _raf.writeFromSync(utf8.encode('${jsonEncode(record)}\n'));
    _raf.flushSync();
  }

  void close() => _raf.closeSync();
}
