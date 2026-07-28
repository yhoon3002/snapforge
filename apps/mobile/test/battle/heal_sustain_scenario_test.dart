import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

/// 힐 K=2 지탱 실패 시나리오 (효과 재조정 ③-a 검증, CC 1차 검증 정책 2026-07-28).
///
/// 힐러(special 95)+아군 4기 클러스터 vs 공격진 5기가 좌측 다리 어귀에서 교전.
/// 기기 체감 게이트("힐만으로 무리가 유지되지 않는가")를 sim 시나리오로 전환:
///  1) 무리 유지 실패 — 힐러가 살아 돌아가는 동안에도 아군 사망이 발생한다.
///  2) K=2 상한이 풀 파이프라인을 관통 — 어느 틱에도 순(net) 회복 유닛 ≤ 2.
///  3) 회복 수혜자는 항상 그 틱의 최저 hp 손상 아군(부분순서: healed.hp ≤ 미선정 후보.hp).
/// (선정 규칙 자체의 단위 검증(타이브레이크·full-HP 슬롯)은 effects_test가 담당.)

UnitSpec _ally(String id) => UnitSpec(
    cardId: id, element: CardElement.metal,
    attack: 20, health: 50, speed: 20, special: 10, cost: 1);

UnitSpec _attacker(String id) => UnitSpec(
    cardId: id, element: CardElement.metal,
    attack: 80, health: 80, speed: 30, special: 10, cost: 1);

// me 덱: 힐러 선두 + 아군(hand.first 순차 배치 → 힐러, a1..a4).
final _meDeck = DeckSpec([
  const UnitSpec(
      cardId: 'healer', element: CardElement.organic,
      attack: 10, health: 50, speed: 20, special: 95, cost: 1,
      effect: EffectId.healAura),
  for (var i = 1; i <= 7; i++) _ally('a$i'),
]);

final _aiDeck = DeckSpec([for (var i = 0; i < 8; i++) _attacker('x$i')]);

void main() {
  test('힐 K=2: 다리 어귀 무리(힐러+아군4)가 공세 하에 유지되지 않는다', () {
    final sim = BattleSim(meDeck: _meDeck, aiDeck: _aiDeck, seed: 7);

    // 좌측 다리(x=72) 남단 클러스터(aura 60 안) + ai 공격진은 북단에서 도하.
    final meDeploys = <(Vec2, int)>[
      (const Vec2(72, 372), 0), // healer(후열)
      (const Vec2(56, 352), 1),
      (const Vec2(88, 352), 2),
      (const Vec2(60, 364), 3),
      (const Vec2(84, 364), 4),
    ];
    final aiDeploys = <(Vec2, int)>[
      (const Vec2(56, 300), 0),
      (const Vec2(88, 300), 1),
      (const Vec2(64, 292), 2),
      (const Vec2(80, 292), 3),
      (const Vec2(72, 284), 4),
    ];

    var meDeathObserved = false;
    var healTicks = 0;
    final seenMeUnitIds = <int>{};

    var prev = sim.state;
    for (var t = 0; t < 1200; t++) {
      for (final (pos, dt) in meDeploys) {
        if (dt == t && sim.state.meHand.isNotEmpty) {
          sim.applyInput(
              DeployInput(cardId: sim.state.meHand.first, pos: pos, tick: t));
        }
      }
      for (final (pos, dt) in aiDeploys) {
        if (dt == t && sim.state.aiHand.isNotEmpty) {
          sim.deployAi(
              DeployInput(cardId: sim.state.aiHand.first, pos: pos, tick: t));
        }
      }
      sim.tick();
      final cur = sim.state;

      final prevById = {
        for (final e in prev.entities)
          if (!e.isStructure && e.owner == Owner.me) e.id: e
      };
      final curMe = [
        for (final e in cur.entities)
          if (!e.isStructure && e.owner == Owner.me) e
      ];
      seenMeUnitIds.addAll(curMe.map((e) => e.id));

      // 1) 사망 검출: 이전 틱 존재하던 me 유닛이 사라짐(제거=사망; 유닛은 탈주 없음).
      final curIds = curMe.map((e) => e.id).toSet();
      if (prevById.keys.any((id) => !curIds.contains(id))) {
        meDeathObserved = true;
      }

      // 2)+3) 순 회복 유닛(생존자 중 hp 증가 = 힐 수혜 확정; 힐이 유일한 hp 증가원).
      //    periodic은 이동·분리 후·교전 전 실행 → 선정 시점 hp=이전 틱 hp,
      //    선정 시점 pos=현재 틱 pos(이후 이동 없음). 같은 틱 피해는 hp를 깎을 뿐이라
      //    net 증가 집합 ⊆ 선정 집합(K=2)이 항상 성립.
      final healed = [
        for (final e in curMe)
          if (prevById.containsKey(e.id) && e.hp > prevById[e.id]!.hp + 1e-9) e
      ];
      expect(healed.length, lessThanOrEqualTo(BattleConfig.healMaxTargets),
          reason: 'tick $t: 순 회복 유닛 ${healed.length}기 > K=2 상한');
      if (healed.isNotEmpty) healTicks++;

      // 3) 최저 hp 우선: 힐 수혜 생존자 h는, 반경 내 손상 상태였는데 힐을 못 받은
      //    생존 후보 c보다 선정 시점 hp가 낮거나 같아야 한다(동률은 id — effects_test 담당).
      final healerSnaps = [
        for (final e in curMe) if (e.effect == EffectId.healAura) e
      ];
      if (healed.isNotEmpty && healerSnaps.length == 1) {
        final healerPos = healerSnaps.single.pos;
        final healedIds = healed.map((e) => e.id).toSet();
        for (final h in healed) {
          for (final c in curMe) {
            if (healedIds.contains(c.id)) continue;
            final cPrev = prevById[c.id];
            if (cPrev == null) continue; // 이번 틱 스폰 — 선정 시점 후보 아님
            final damaged = cPrev.hp < cPrev.maxHp - 1e-9;
            final inAura =
                c.pos.distanceTo(healerPos) <= BattleConfig.auraRadius;
            if (!damaged || !inAura) continue;
            expect(prevById[h.id]!.hp, lessThanOrEqualTo(cPrev.hp + 1e-6),
                reason: 'tick $t: 힐 수혜 ${h.cardId}(hp ${prevById[h.id]!.hp})가 '
                    '더 낮은 미선정 후보 ${c.cardId}(hp ${cPrev.hp})를 제쳤다');
          }
        }
      }

      prev = cur;
    }

    // 시나리오가 실제로 성립했는지(비어있는 통과 방지).
    expect(seenMeUnitIds.length, greaterThanOrEqualTo(5),
        reason: 'me 배치 5기(힐러+아군4)가 필드에 등장해야 한다');
    expect(healTicks, greaterThanOrEqualTo(20),
        reason: '힐이 유의미하게 발동해야 시나리오가 성립(관측 $healTicks틱)');

    // 핵심: K=2 상한 하에서 무리 유지 실패 — 힐에도 불구하고 아군 사망 발생.
    expect(meDeathObserved, isTrue,
        reason: '힐러+아군4 무리가 공세 하에 사망 없이 유지되면 K=2 체감 목표(무한 지탱 차단) 미달');
  });
}
