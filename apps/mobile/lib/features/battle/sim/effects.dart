import '../../../data/models/card_element.dart';
import '../../../data/models/effect_id.dart';
import 'battle_config.dart';
import 'battle_field.dart';
import 'combat.dart';
import 'entity.dart';

/// explode가 적 구조물 파괴 시 크라운 델타.
class CrownDelta {
  final int me;
  final int ai;
  const CrownDelta(this.me, this.ai);
  static const zero = CrownDelta(0, 0);
}

/// periodic 효과(매 틱) — healAura. id순 호출 전제.
void applyPeriodicEffects(List<Entity> ordered) {
  for (final src in ordered) {
    if (!src.isAlive || src.effect != EffectId.healAura) continue;
    final heal = src.special * BattleConfig.healPerSecK / BattleConfig.tickRate;
    if (heal <= 0) continue;
    for (final e in ordered) {
      // 아군 유닛만(구조물 제외)
      if (e.owner != src.owner || !e.isAlive || e.isStructure) continue;
      if (e.pos.distanceTo(src.pos) > BattleConfig.auraRadius) continue;
      e.hp = (e.hp + heal).clamp(0.0, e.maxHp); // 가산+clamp(교환법칙)
    }
  }
}

/// on-deploy 효과 — shield. 배치 직후 호출.
/// 순회는 삽입 순서(정렬 X)지만 `shieldHp +=`(가산)이라 결과 순서 무관 → 결정성 OK.
void applyDeployEffect(Entity deployed, List<Entity> entities) {
  switch (deployed.effect) {
    case EffectId.shield:
      final amount = deployed.special * BattleConfig.shieldK;
      for (final e in entities) {
        // 아군 유닛만(구조물 제외 — 타워 버프로 수비 과강화 방지)
        if (e.owner != deployed.owner || !e.isAlive || e.isStructure) continue;
        if (e.pos.distanceTo(deployed.pos) > BattleConfig.shieldRadius) continue;
        e.shieldHp += amount; // stack(가산, 순서 무관)
      }
      break;
    case EffectId.none:
    case EffectId.explode:
    case EffectId.healAura:
      break;
  }
}

/// on-death 효과 — explode. §3 동결·단일패스. 구조물 파괴 크라운 델타.
CrownDelta resolveDeaths(List<Entity> entities) {
  // §3: 이번 컷의 폭발 사망자만 **먼저 동결**(AoE로 죽는 유닛은 미포함 = 연쇄 없음).
  final victims = <Entity>[
    for (final e in entities)
      if (e.hp <= 0 && e.effect == EffectId.explode) e
  ]..sort((a, b) => a.id.compareTo(b.id));
  var me = 0, ai = 0;
  for (final v in victims) {
    final base = v.special * BattleConfig.explodeDamageK;
    if (base <= 0) continue;
    for (final e in entities) {
      if (e.owner == v.owner || !e.isAlive) continue; // 적·생존만(friendly fire 없음)
      if (e.pos.distanceTo(v.pos) > BattleConfig.explodeRadius) continue;
      // typed: 공격과 일관되게 elementMultiplier 적용
      final died = applyDamage(e, base * elementMultiplier(v.element, e.element));
      if (died && e.isStructure) {
        if (v.owner == Owner.me) {
          me++;
        } else {
          ai++;
        }
      }
    }
  }
  return CrownDelta(me, ai);
}
