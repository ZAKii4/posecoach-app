import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/session/emergency_contact.dart';

void main() {
  test('phone numbers are cleaned, or refused', () {
    expect(normalizeNumber(' 06 12-34.56 (78) '), '0612345678');
    expect(normalizeNumber('+212 6 12 34 56 78'), '+212612345678');
    expect(normalizeNumber('12345'), isNull); // too short
    expect(normalizeNumber('+1234567890123456'), isNull); // 16 digits
    expect(normalizeNumber('06 12 ab 56 78'), isNull);
    expect(normalizeNumber(''), isNull);
  });

  test(
    'the file store saves, reloads, forgets, and survives a damaged file',
    () async {
      final dir = await Directory.systemTemp.createTemp('contact');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/contact.json');
      final store = FileContactStore(file);
      expect(await store.load(), isNull);
      await store.save('0612345678');
      expect(await FileContactStore(file).load(), '0612345678');
      await store.save(null);
      expect(await store.load(), isNull);
      await file.writeAsString('{not json');
      expect(await store.load(), isNull);
    },
  );
}
