import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_screen.dart';
import 'package:snapforge/features/battle/sim/sandbox_config.dart';
import 'package:snapforge/data/mock/mock_data.dart';

void main() {
  // 샌드박스 나가기 = 진행 중 전투를 중도 이탈하는 첫 경로(무제한이면 결과 오버레이가
  // 안 뜨므로). controller/게임 dispose가 깨끗한지(누수·예외 없음) 검증.
  testWidgets('샌드박스 중도 이탈: 나가기 탭 → pop + dispose 클린(예외 없음)',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: const Scaffold(body: Center(child: Text('home'))),
    ));

    nav.currentState!.push(MaterialPageRoute(
      builder: (_) => BattleScreen(
        playerDeck: mockCollection.take(8).toList(),
        seed: 1,
        sandbox: const SandboxConfig(
            infiniteEnergy: true, towerHpMultiplier: 10, unlimitedTime: true),
      ),
    ));
    await tester.pump(); // 라우트 전환 시작
    await tester.pump(const Duration(milliseconds: 350)); // 전환 완료 + 첫 게임 프레임

    // sandbox active → 나가기 버튼만 이탈 수단(결과 오버레이 없음)
    expect(find.byKey(const Key('sandbox-leave')), findsOneWidget);
    expect(find.byKey(const Key('sandbox-badge')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sandbox-leave')));
    await tester.pump(); // pop 시작
    await tester.pump(const Duration(milliseconds: 350)); // pop 완료 → dispose 실행

    expect(find.text('home'), findsOneWidget); // 전투 화면 이탈 완료
    expect(find.byType(BattleScreen), findsNothing);
    expect(tester.takeException(), isNull); // dispose 예외/타이머 누수 없음
  });
}
