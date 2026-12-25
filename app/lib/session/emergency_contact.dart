/// Lot 3, F11: the emergency contact, kept on the phone only (`contact.json` in the app's
/// documents folder). Never sent anywhere, never in Git.
library;

import 'dart:convert';
import 'dart:io';

/// Digits with an optional leading "+", 6 to 15 digits (E.164 has at most 15); spaces, dots,
/// dashes and brackets are removed. Null when it does not look like a phone number.
String? normalizeNumber(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'[\s.\-()]'), '');
  final match = RegExp(r'^\+?\d{6,15}$').hasMatch(cleaned);
  return match ? cleaned : null;
}

abstract class ContactStore {
  Future<String?> load();
  Future<void> save(String? number);
}

class FileContactStore implements ContactStore {
  FileContactStore(this.file);

  final File file;

  @override
  Future<String?> load() async {
    try {
      if (!await file.exists()) return null;
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final number = data['number'];
      return number is String ? normalizeNumber(number) : null;
    } on Object {
      return null; // damaged file: no contact rather than a wrong one
    }
  }

  @override
  Future<void> save(String? number) async {
    if (number == null) {
      if (await file.exists()) await file.delete();
      return;
    }
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({'number': number}), flush: true);
  }
}

class MemoryContactStore implements ContactStore {
  MemoryContactStore([this.number]);

  String? number;

  @override
  Future<String?> load() async => number;

  @override
  Future<void> save(String? value) async => number = value;
}
