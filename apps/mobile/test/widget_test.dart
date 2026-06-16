import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:snapforge/app.dart';

void main() {
  testWidgets('앱이 홈 셸과 하단 탭으로 뜬다', (WidgetTester tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);

    await tester.pumpWidget(const SnapforgeApp());
    await tester.pump();

    // 하단 네비게이션 탭 라벨이 보인다.
    expect(find.text('홈'), findsOneWidget);
    expect(find.text('컬렉션'), findsOneWidget);
    expect(find.text('촬영'), findsOneWidget);
  });
}
