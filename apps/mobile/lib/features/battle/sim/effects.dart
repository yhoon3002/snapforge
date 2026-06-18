import '../../../data/models/effect_id.dart';
import 'battle_config.dart';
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
  // C4에서 구현.
  return CrownDelta.zero;
}
