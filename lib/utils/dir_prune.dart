import 'dart:io';

/// Deletes the oldest entries (files or folders) of [dir], oldest first, until
/// at most [maxCount] entries and [maxBytes] of file bytes remain, and also
/// any older than [maxAge]. Names for which [keep] is true are never touched
/// or counted. Best effort: errors are swallowed. Returns the deleted names.
Future<List<String>> pruneDir(
  Directory dir, {
  int? maxCount,
  int? maxBytes,
  Duration? maxAge,
  bool Function(String name)? keep,
}) async {
  final deleted = <String>[];
  try {
    final items = <({FileSystemEntity e, String name, DateTime at, int size})>[];
    await for (final e in dir.list()) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (keep?.call(name) ?? false) continue;
      final st = await e.stat();
      items.add((e: e, name: name, at: st.modified, size: e is File ? st.size : 0));
    }
    items.sort((a, b) => a.at.compareTo(b.at));
    var count = items.length;
    var bytes = items.fold<int>(0, (s, i) => s + i.size);
    final cutoff = maxAge == null ? null : DateTime.now().subtract(maxAge);
    for (final i in items) {
      final old = cutoff != null && i.at.isBefore(cutoff);
      final over = (maxCount != null && count > maxCount) ||
          (maxBytes != null && bytes > maxBytes);
      if (!old && !over) break; // sorted: everything after is newer
      await i.e.delete(recursive: true);
      deleted.add(i.name);
      count--;
      bytes -= i.size;
    }
  } catch (_) {}
  return deleted;
}
