/// A list kept on the phone, one JSON object per line. A damaged line is skipped when read,
/// never guessed, and kept as it is when another one is removed.
library;

import 'dart:convert';
import 'dart:io';

class JsonLines<T> {
  JsonLines(this.file, {required this.encode, required this.decode});

  final File file;
  final Map<String, dynamic> Function(T value) encode;
  final T Function(Map<String, dynamic> json) decode;

  T? _read(String line) {
    if (line.trim().isEmpty) return null;
    try {
      return decode(jsonDecode(line) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<List<T>> load() async {
    if (!await file.exists()) return [];
    return [for (final line in await file.readAsLines()) ?_read(line)];
  }

  Future<void> add(T value) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(
      '${jsonEncode(encode(value))}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  /// Rewrites the file without the first line describing [value] (compared after decoding,
  /// so key order does not matter); false when none matched. Written beside then renamed:
  /// a crash never leaves half a file.
  Future<bool> remove(T value) async {
    if (!await file.exists()) return false;
    final target = jsonEncode(encode(value));
    var removed = false;
    final kept = <String>[];
    for (final line in await file.readAsLines()) {
      final read = removed ? null : _read(line);
      if (read != null && jsonEncode(encode(read)) == target) {
        removed = true;
      } else {
        kept.add(line);
      }
    }
    if (!removed) return false;
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      kept.isEmpty ? '' : '${kept.join('\n')}\n',
      flush: true,
    );
    await tmp.rename(file.path);
    return true;
  }
}
