import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/combat.dart';
import 'package:snapforge/features/battle/sim/effects.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/data/models/effect_id.dart';

Entity _unit(int id, Owner owner, Vec2 pos,
        {EffectId effect = EffectId.none,
        int special = 20,
        int health = 100,
        CardElement element = CardElement.metal}) =>
    Entity.unit(
      id: id,
      owner: owner,
      pos: pos,
      spec: UnitSpec(
        cardId: 'u$id',
        element: element,
        attack: 10,
        health: health,
        speed: 20,
        special: special,
        cost: 2,
        effect: effect,
      ),
    );

void main() {
  test('applyDamage: 실드 우선 흡수 → hp, 사망 판정', () {
    final e = _unit(1, Owner.me, const Vec2(0, 0), health: 50)..hp = 50; // hp 고정(스케일 무관 절대값 검증)
    e.shieldHp = 30;
    expect(applyDamage(e, 20), isFalse); // 실드 30→10, hp 50
    expect(e.shieldHp, 10);
    expect(e.hp, 50);
    expect(applyDamage(e, 25), isFalse); // 실드 10흡수, 15 → hp 35
    expect(e.shieldHp, 0);
    expect(e.hp, 35);
    expect(applyDamage(e, 40), isTrue); // hp 35→0 사망
    expect(e.hp, 0);
  });

  test('shield on-deploy: 자신+반경내 아군에 stack, 적·반경밖 제외', () {
    final deployed =
        _unit(1, Owner.me, const Vec2(100, 100), effect: EffectId.shield, special: 20);
    final ally = _unit(2, Owner.me, const Vec2(120, 100)); // 반경 내
    final farAlly = _unit(3, Owner.me, const Vec2(400, 100)); // 반경 밖
    final enemy = _unit(4, Owner.ai, const Vec2(110, 100)); // 반경 내·적
    final all = [deployed, ally, farAlly, enemy];
    applyDeployEffect(deployed, all);
    final amt = 20 * BattleConfig.shieldK;
    expect(deployed.shieldHp, closeTo(amt, 1e-9));
    expect(ally.shieldHp, closeTo(amt, 1e-9));
    expect(farAlly.shieldHp, 0);
    expect(enemy.shieldHp, 0);
  });

  test('shield stack: 2회 부여=합(순서 무관)', () {
    final a =
        _unit(1, Owner.me, const Vec2(0, 0), effect: EffectId.shield, special: 10);
    final b =
        _unit(2, Owner.me, const Vec2(0, 0), effect: EffectId.shield, special: 30);
    final all = [a, b];
    applyDeployEffect(a, all);
    applyDeployEffect(b, all);
    // 같은 위치·같은 편 → 각자/서로 부여. a:+10K,b:+10K 후 a:+30K,b:+30K = 각 40K
    expect(a.shieldHp, closeTo(40 * BattleConfig.shieldK, 1e-9));
    expect(b.shieldHp, closeTo(40 * BattleConfig.shieldK, 1e-9));
  });

  test('shield: 아군 구조물 제외(유닛만)', () {
    final tower = Entity.structure(id: 9, spec: BattleField.towersFor(Owner.me).first);
    final deployed = _unit(1, Owner.me, Vec2(tower.pos.x, tower.pos.y),
        effect: EffectId.shield, special: 20);
    applyDeployEffect(deployed, [deployed, tower]);
    expect(deployed.shieldHp, closeTo(20 * BattleConfig.shieldK, 1e-9)); // 자신(유닛) O
    expect(tower.shieldHp, 0); // 구조물 X
  });

  test('healAura: 반경내 아군(자신포함) 회복·maxHp clamp, 적 제외', () {
    final src = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.healAura, special: 30, health: 100)
      ..hp = 50;
    final ally = _unit(2, Owner.me, const Vec2(120, 100), health: 100)..hp = 50;
    final far = _unit(3, Owner.me, const Vec2(400, 100), health: 100)..hp = 50;
    final enemy = _unit(4, Owner.ai, const Vec2(110, 100), health: 100)..hp = 50;
    applyPeriodicEffects([src, ally, far, enemy]);
    final heal = 30 * BattleConfig.healPerSecK / BattleConfig.tickRate;
    expect(src.hp, closeTo(50 + heal, 1e-9));
    expect(ally.hp, closeTo(50 + heal, 1e-9));
    expect(far.hp, 50);
    expect(enemy.hp, 50);
  });

  test('healAura: maxHp clamp + 2소스 교환법칙', () {
    final s1 = _unit(1, Owner.me, const Vec2(0, 0),
        effect: EffectId.healAura, special: 30, health: 100);
    final s2 = _unit(2, Owner.me, const Vec2(0, 0),
        effect: EffectId.healAura, special: 30, health: 100);
    final t = _unit(3, Owner.me, const Vec2(0, 0), health: 100);
    t.hp = t.maxHp - 1; // maxHp 직전(스케일 무관): 2*heal(1.2) > 1 → clamp
    applyPeriodicEffects([s1, s2, t]);
    expect(t.hp, t.maxHp); // maxHp 초과분 clamp
  });

  test('healAura: 소스 순서 바꿔도 동일(교환법칙 직접 검증)', () {
    double run(bool reversed) {
      final s1 = _unit(1, Owner.me, const Vec2(0, 0),
          effect: EffectId.healAura, special: 30, health: 100);
      final s2 = _unit(2, Owner.me, const Vec2(0, 0),
          effect: EffectId.healAura, special: 17, health: 100);
      final t = _unit(3, Owner.me, const Vec2(0, 0), health: 100)..hp = 40;
      applyPeriodicEffects(reversed ? [s2, s1, t] : [s1, s2, t]);
      return t.hp;
    }

    expect(run(false), closeTo(run(true), 1e-12));
  });

  test('shield: 부여 순서 바꿔도 동일(stack 교환법칙)', () {
    double run(bool reversed) {
      final a = _unit(1, Owner.me, const Vec2(0, 0),
          effect: EffectId.shield, special: 13);
      final b = _unit(2, Owner.me, const Vec2(0, 0),
          effect: EffectId.shield, special: 29);
      final all = [a, b];
      if (reversed) {
        applyDeployEffect(b, all);
        applyDeployEffect(a, all);
      } else {
        applyDeployEffect(a, all);
        applyDeployEffect(b, all);
      }
      return a.shieldHp;
    }

    expect(run(false), closeTo(run(true), 1e-12));
  });

  test('healAura: 아군 구조물 제외(유닛만)', () {
    final tower = Entity.structure(id: 9, spec: BattleField.towersFor(Owner.me).first)
      ..hp = 100;
    final src = _unit(1, Owner.me, Vec2(tower.pos.x, tower.pos.y),
        effect: EffectId.healAura, special: 30, health: 100)
      ..hp = 50;
    applyPeriodicEffects([src, tower]);
    final heal = 30 * BattleConfig.healPerSecK / BattleConfig.tickRate;
    expect(src.hp, closeTo(50 + heal, 1e-9)); // 자신(유닛) O
    expect(tower.hp, 100); // 구조물 X
  });

  test('A2: 손상 3기 중 최저 hp 2기만 회복(K=healMaxTargets)', () {
    // 힐러(만피=후보 아님) + 손상 아군 3기(hp 10/20/30) 전부 반경 내
    final src = _unit(9, Owner.me, const Vec2(100, 100),
        effect: EffectId.healAura, special: 30, health: 100); // 만피
    final a = _unit(1, Owner.me, const Vec2(110, 100), health: 100)..hp = 10;
    final b = _unit(2, Owner.me, const Vec2(120, 100), health: 100)..hp = 20;
    final c = _unit(3, Owner.me, const Vec2(130, 100), health: 100)..hp = 30;
    applyPeriodicEffects([src, a, b, c]);
    final heal = 30 * BattleConfig.healPerSecK / BattleConfig.tickRate;
    expect(a.hp, closeTo(10 + heal, 1e-9)); // 최저 hp → 회복
    expect(b.hp, closeTo(20 + heal, 1e-9)); // 2번째 최저 → 회복
    expect(c.hp, 30); // K=2 초과 → 미회복
  });

  test('A2: full-HP 아군은 슬롯을 소비하지 않는다', () {
    // 판별력: 이질 maxHp — 만피 저maxHp 2기(hp 22 = 10×2.2)가 손상 유닛(hp 50)보다
    // raw hp가 낮음 → hp<maxHp 필터가 없으면 만피 2기가 상위 K를 차지해 손상 미회복.
    final src = _unit(9, Owner.me, const Vec2(100, 100),
        effect: EffectId.healAura, special: 30, health: 100); // 만피
    final full1 = _unit(1, Owner.me, const Vec2(110, 100), health: 10); // 만피 hp 22
    final full2 = _unit(2, Owner.me, const Vec2(120, 100), health: 10); // 만피 hp 22
    final dmg = _unit(3, Owner.me, const Vec2(130, 100), health: 100)..hp = 50;
    applyPeriodicEffects([src, full1, full2, dmg]);
    final heal = 30 * BattleConfig.healPerSecK / BattleConfig.tickRate;
    expect(dmg.hp, closeTo(50 + heal, 1e-9)); // 만피가 슬롯 안 먹음 → 손상 회복
    expect(full1.hp, full1.maxHp); // 만피 불변(슬롯 미소비)
    expect(full2.hp, full2.maxHp);
    expect(src.hp, src.maxHp);
  });

  test('A2: hp 동률은 id 오름차순 타이브레이크', () {
    // 동일 hp 손상 3기(id 1,2,3, 리스트엔 역순) → id 1,2만 회복
    final src = _unit(9, Owner.me, const Vec2(100, 100),
        effect: EffectId.healAura, special: 30, health: 100); // 만피
    final a = _unit(1, Owner.me, const Vec2(110, 100), health: 100)..hp = 20;
    final b = _unit(2, Owner.me, const Vec2(120, 100), health: 100)..hp = 20;
    final c = _unit(3, Owner.me, const Vec2(130, 100), health: 100)..hp = 20;
    applyPeriodicEffects([src, c, b, a]); // 삽입 역순: 정렬(id)이 선정 결정 증명
    final heal = 30 * BattleConfig.healPerSecK / BattleConfig.tickRate;
    expect(a.hp, closeTo(20 + heal, 1e-9)); // id 1 → 회복
    expect(b.hp, closeTo(20 + heal, 1e-9)); // id 2 → 회복
    expect(c.hp, 20); // id 3 → 타이브레이크 탈락
  });

  test('explode 단일패스(연쇄 없음): AoE로 죽은 폭발유닛은 안 터짐', () {
    // A(me,explode,hp=0=전투사망) → AoE가 B(ai,explode) 죽임. C(me)는 A 반경밖·B 반경안.
    final a = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.explode, special: 50)
      ..hp = 0;
    final b = _unit(2, Owner.ai, const Vec2(140, 100),
        effect: EffectId.explode, special: 50, health: 30)
      ..hp = 30; // hp 고정: A 폭발 60 > 30 처치(스케일 무관)
    final c = _unit(3, Owner.me, const Vec2(175, 100), health: 100);
    final crowns = resolveDeaths([a, b, c]);
    expect(b.hp, lessThanOrEqualTo(0)); // A가 B 처치(dist40<45, dmg60>30)
    expect(c.hp, c.maxHp); // B가 안 터져 C 무손상(연쇄 없음)
    expect(crowns.me, 0);
    expect(crowns.ai, 0);
  });

  test('explode: 반경내 적 유닛 피해 + 구조물 파괴 크라운', () {
    final a = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.explode, special: 50)
      ..hp = 0;
    final enemyUnit = _unit(2, Owner.ai, const Vec2(120, 100), health: 100);
    final tower = Entity.structure(id: 9, spec: BattleField.towersFor(Owner.ai).first)
      ..hp = 5;
    final a2 = _unit(3, Owner.me, Vec2(tower.pos.x, tower.pos.y),
        effect: EffectId.explode, special: 50)
      ..hp = 0;
    final crowns = resolveDeaths([a, enemyUnit, a2, tower]);
    expect(enemyUnit.hp, lessThan(enemyUnit.maxHp)); // 피해(스케일 무관)
    expect(tower.hp, lessThanOrEqualTo(0)); // 파괴
    expect(crowns.me, 1); // me 폭발이 ai 구조물 파괴
  });

  test('explode: ai 폭발이 me 구조물 파괴 시 crowns.ai 귀속(반대 분기)', () {
    final tower = Entity.structure(id: 9, spec: BattleField.towersFor(Owner.me).first)
      ..hp = 5;
    final aiBomb = _unit(1, Owner.ai, Vec2(tower.pos.x, tower.pos.y),
        effect: EffectId.explode, special: 50)
      ..hp = 0;
    final crowns = resolveDeaths([aiBomb, tower]);
    expect(tower.hp, lessThanOrEqualTo(0));
    expect(crowns.ai, 1);
    expect(crowns.me, 0);
  });

  test('explode AoE에 elementMultiplier 적용(typed, 공격과 일관)', () {
    // metal 폭발 vs organic 적 → 1.3배
    final a = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.explode, special: 50, element: CardElement.metal)
      ..hp = 0;
    final org = _unit(2, Owner.ai, const Vec2(120, 100),
        health: 1000, element: CardElement.organic);
    final before = org.hp; // 스케일 무관: 피해 델타로 검증
    resolveDeaths([a, org]);
    final expected = 50 * BattleConfig.explodeDamageK * 1.3;
    expect(before - org.hp, closeTo(expected, 1e-6));
  });
}
