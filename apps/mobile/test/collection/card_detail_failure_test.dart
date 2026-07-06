import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/data/walk_pose_service.dart';
import 'package:snapforge/features/collection/card_detail_screen.dart';

class _FakeStatus implements PoseStatusClient {
  final ({String status, int retryCount})? result;
  _FakeStatus(this.result);
  @override
  Future<({String status, int retryCount})?> fetchPoseStatus(String kind, String key) async => result;
  @override
  Future<void> retryPose(String kind, String key) async {}
}

OwnedCard _card() => OwnedCard(
  id: 'x', name: '테스트', element: CardElement.metal, rarity: CardRarity.common,
  icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
  effectName: 'e', effectDesc: 'd', canonicalKey: 'k'); // 포즈 없음 → 조회 대상

Future<void> _pump(WidgetTester t, PoseStatusClient c) async {
  await t.pumpWidget(MaterialApp(home: CardDetailScreen(card: _card(), statusClient: c)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('failed && retry>=3 → 재시도/삭제 버튼', (t) async {
    await _pump(t, _FakeStatus((status: 'failed', retryCount: 3)));
    expect(find.text('다시 시도'), findsWidgets);
    expect(find.text('카드 삭제'), findsWidgets);
  });
  testWidgets('pending → ⏳, 버튼 없음', (t) async {
    await _pump(t, _FakeStatus((status: 'pending', retryCount: 0)));
    expect(find.text('다시 시도'), findsNothing);
  });
  testWidgets('조회 실패(null) → ⏳ 폴백, 실패 UI 없음', (t) async {
    await _pump(t, _FakeStatus(null));
    expect(find.text('다시 시도'), findsNothing);
    expect(find.text('카드 삭제'), findsNothing);
  });
}
