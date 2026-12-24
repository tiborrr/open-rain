import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app takes the time from `clock.now()`, so tests can move it', () {
    final uses = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where(
          (f) => f.readAsStringSync().contains(
            RegExp(r'DateTime\.(now|timestamp)\b'),
          ),
        )
        .map((f) => f.path);

    expect(uses, isEmpty);
  });
}
