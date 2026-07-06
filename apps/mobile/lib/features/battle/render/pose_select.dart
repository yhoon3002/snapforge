import '../../../data/models/attack_type.dart';
import '../sim/battle_state.dart';

/// 투사체를 쏘는가(구조물 또는 원거리 병종). 순수 — 렌더 분기 판정(사거리 확장 v1).
/// true → 구조물 것과 동일한 `_Projectile` 재사용, strike 잽(lunge) 미트리거.
bool firesProjectile(EntitySnapshot e) =>
    e.isStructure || e.attackType == AttackType.ranged;

/// 2프레임 워크사이클: 이동 중 + walk 존재 시 시간에 따라 idle↔walk 프레임을 교대(다리
/// 교대 효과). true=walk 프레임, false=idle 프레임. 정지·walk 없음·interval<=0 → false.
/// [phaseOffset]으로 유닛별 교대 시점을 어긋내 군무(동시 교대)를 막는다.
/// 순수(ui.Image 무관·시간 주입). sim/결정성과 무관 — 렌더 전용.
bool walkFrameOn({
  required bool moving,
  required bool hasWalk,
  required double elapsed,
  required double interval,
  double phaseOffset = 0,
}) {
  if (!moving || !hasWalk || interval <= 0) return false;
  return ((elapsed / interval) + phaseOffset).floor().isOdd;
}

/// attack 포즈 스왑 판정: 공격 창(active) 안이고 attack 아트가 있을 때만(hasAttack).
/// 순수 — attack 아트 없는 카드(preset/mock)는 항상 false → 기존 walk/idle 경로 불변.
bool attackPoseOn({required bool active, required bool hasAttack}) =>
    active && hasAttack;
