import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/deck/deck_builder_screen.dart';

void main() {
  testWidgets('덱빌더가 뜬다(스모크) — 미완성 게이트 배선 후 크래시 없음', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DeckBuilderScreen()));
    await tester.pump();
    expect(find.text('덱 편집'), findsOneWidget);
  });
}
