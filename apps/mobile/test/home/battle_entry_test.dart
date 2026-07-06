import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/home/home_screen.dart';

void main() {
  testWidgets('홈이 뜨고 전투 시작 버튼 존재(배선 후 크래시 없음)', (tester) async {
    // 기본 테스트 서피스(800x600)에서는 HomeScreen 콘텐츠가 RenderFlex 오버플로를
    // 일으키므로 다른 전체화면 위젯 테스트(widget_test.dart 등)와 동일하게 실기기
    // 근사 크기로 키운다.
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pump();
    expect(find.text('전투 시작'), findsOneWidget);
  });
}
