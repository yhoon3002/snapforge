import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/ai_preset.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/effect_id.dart';
import 'package:snapforge/data/mock/mock_data.dart';

BattleController _ctrl() => BattleController(
      playerDeck: toDeckSpec(mockCollection.take(8).toList()),
      aiDeck: aiPresetDeck(),
      seed: 1,
    );

void main() {
  test('advance(0.1s)면 30Hz로 3틱 진행', () {
    final c = _ctrl();
    c.advance(0.1); // 0.1 * 30 = 3틱
    expect(c.state.tick, 3);
  });

  test('alpha는 [0,1) 보간 계수', () {
    final c = _ctrl();
    c.advance(1 / 30 / 2); // 반 틱
    expect(c.state.tick, 0);
    expect(c.alpha, closeTo(0.5, 1e-6));
  });

  test('enqueueDeploy → 다음 advance에서 유닛 스폰', () {
    final c = _ctrl();
    final cardId = c.state.meHand.first;
    c.enqueueDeploy(cardId, const Vec2(180, 400));
    c.advance(1 / 30); // 1틱
    expect(
        c.state.entities.any((e) => !e.isStructure && e.owner == Owner.me),
        isTrue);
  });

  test('renderEntities: 스폰된 유닛이 목록에 있음(드롭 아님)', () {
    final c = _ctrl();
    c.enqueueDeploy(c.state.meHand.first, const Vec2(180, 400));
    c.advance(1 / 30);
    final r = c.renderEntities();
    expect(r.isNotEmpty, isTrue);
  });

  test('interpolateEntities: 스폰=current 즉시, 사망=드롭, 양쪽=lerp', () {
    final spawnedOnly = interpolateEntities(
      prev: const [],
      current: [const RenderSnapshotStub(id: 1, x: 10, y: 20)],
      alpha: 0.5,
    );
    expect(spawnedOnly.length, 1);
    expect(spawnedOnly.first.x, 10); // 스폰=current 즉시(보간 안 함)

    final diedDropped = interpolateEntities(
      prev: [const RenderSnapshotStub(id: 1, x: 10, y: 20)],
      current: const [],
      alpha: 0.5,
    );
    expect(diedDropped, isEmpty); // 사망=드롭

    final lerped = interpolateEntities(
      prev: [const RenderSnapshotStub(id: 1, x: 0, y: 0)],
      current: [const RenderSnapshotStub(id: 1, x: 10, y: 20)],
      alpha: 0.5,
    );
    expect(lerped.single.x, closeTo(5, 1e-9));
    expect(lerped.single.y, closeTo(10, 1e-9));
  });

  test('스냅샷 effect·shieldHp 노출(기본값 none/0)', () {
    final c = _ctrl();
    c.advance(1 / 30);
    final any = c.state.entities.first;
    expect(any.effect, isA<EffectId>());
    expect(any.shieldHp, isA<double>());
  });

  test('EntitySnapshot.targetId: 교전 시 공격자가 타깃 id 노출', () {
    final c = _ctrl();
    var sawTarget = false;
    for (var i = 0; i < 2000 && !sawTarget; i++) {
      if (i % 90 == 0 && c.state.meHand.isNotEmpty) {
        c.enqueueDeploy(c.state.meHand.first, const Vec2(72, 340));
      }
      c.advance(1 / 30);
      final ids = {for (final e in c.state.entities) e.id};
      sawTarget = c.state.entities.any((e) =>
          e.owner == Owner.me &&
          !e.isStructure &&
          e.targetId != null &&
          ids.contains(e.targetId));
    }
    expect(sawTarget, isTrue);
  });

  test('removedThisStep: 직전 틱 제거(사망)된 엔티티 id 검출', () {
    final c = _ctrl();
    var sawRemoved = false;
    for (var i = 0; i < 3000 && !sawRemoved; i++) {
      // 주기적 배치로 교전 유발 → 결국 사망(제거) 발생
      if (i % 90 == 0 && c.state.meHand.isNotEmpty) {
        c.enqueueDeploy(c.state.meHand.first, const Vec2(72, 340));
      }
      c.advance(1 / 30);
      if (c.removedThisStep().isNotEmpty) sawRemoved = true;
    }
    expect(sawRemoved, isTrue);
  });

  test('damagedThisStep: 직전 틱 hp 하락 엔티티 id 집합 + prevState 노출', () {
    final c = _ctrl();
    c.enqueueDeploy(c.state.meHand.first, const Vec2(180, 340));
    c.advance(1 / 30);
    expect(c.prevState, isNotNull);
    var sawDamage = false;
    for (var i = 0; i < 400; i++) {
      c.advance(1 / 30);
      if (c.damagedThisStep().isNotEmpty) sawDamage = true;
    }
    expect(sawDamage, isTrue);
  });
}
