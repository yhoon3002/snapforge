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
  // C3에서 구현.
}

/// on-deploy 효과 — shield. 배치 직후 호출.
void applyDeployEffect(Entity deployed, List<Entity> entities) {
  // C2에서 구현.
}

/// on-death 효과 — explode. §3 동결·단일패스. 구조물 파괴 크라운 델타.
CrownDelta resolveDeaths(List<Entity> entities) {
  // C4에서 구현.
  return CrownDelta.zero;
}
