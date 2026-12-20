import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no build-time keys: the app is public, so a built-in key would leak', () {
    final uses = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('fromEnvironment'))
        .map((f) => f.path);

    expect(uses, isEmpty);
  });
}
