import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sim/ 전체가 package:flutter를 import하지 않는다(순수 Dart)', () {
    final dir = Directory('lib/features/battle/sim');
    expect(dir.existsSync(), isTrue,
        reason: 'sim 디렉터리가 있어야 함(작업 디렉터리=apps/mobile)');
    final offenders = <String>[];
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('package:flutter/') ||
          src.contains("import 'dart:ui'")) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty,
        reason: '순수성 위반(시뮬은 flutter/dart:ui 금지): $offenders');
  });
}
