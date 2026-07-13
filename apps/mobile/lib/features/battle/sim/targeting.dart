import 'battle_config.dart';
import 'battle_field.dart';
import 'entity.dart';
import 'vec2.dart';

/// 비구조 유닛 타깃: aggro 내 2D 최근접 적 유닛, 없으면 최근접 적 구조물. id 타이브레이크.
Entity? acquireTarget(Entity unit, List<Entity> all) {
  if (unit.isStructure) return _structureTarget(unit, all);
  final enemy = BattleField.enemyOf(unit.owner);
  Entity? bestUnit;
  var bu = double.infinity;
  Entity? bestStruct;
  var bs = double.infinity;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive) continue;
    final d = unit.pos.distanceTo(e.pos);
    if (e.isStructure) {
      if (d < bs || (d == bs && (bestStruct == null || e.id < bestStruct.id))) {
        bs = d;
        bestStruct = e;
      }
    } else {
      if (d <= BattleConfig.aggroRadius &&
          (d < bu || (d == bu && (bestUnit == null || e.id < bestUnit.id)))) {
        bu = d;
        bestUnit = e;
      }
    }
  }
  return bestUnit ?? bestStruct;
}

/// 구조물 타깃: 사거리 내 2D 최근접 적.
Entity? _structureTarget(Entity tower, List<Entity> all) {
  final enemy = BattleField.enemyOf(tower.owner);
  Entity? best;
  var bestD = double.infinity;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive) continue;
    final d = tower.pos.distanceTo(e.pos);
    if (d <= tower.range &&
        (d < bestD || (d == bestD && e.id < best!.id))) { // 명시적 id 타이브레이크
      bestD = d;
      best = e;
    }
  }
  return best;
}

/// 이동 목표(다리 라우팅, 코너 컷 금지). 같은 편=직행 / 미건넘·다리밖=다리입구 / 미건넘·다리안=x고정 y전진.
Vec2 moveGoal(Entity unit, Entity target) {
  if (BattleField.sameSide(unit.pos, target.pos)) return target.pos;
  if (!BattleField.nearBridgeX(unit.pos.x)) {
    return Vec2(BattleField.nearestBridgeX(unit.pos.x), BattleConfig.riverY);
  }
  return Vec2(BattleField.nearestBridgeX(unit.pos.x), target.pos.y);
}

/// 타깃을 향해 한 틱 이동/공격. 같은 편+사거리 내면 attacking(정지), 아니면 라우팅 이동.
/// 강 구간에서는 x를 다리 폭으로 하드 클램프(코너 컷 방지).
void stepToward(Entity unit, Entity target) {
  // 교전 허용: 같은 편 또는 둘 다 다리 위(다리 국소 우회 — 개활지 강-건너 규칙 보존).
  final canEngage = BattleField.sameSide(unit.pos, target.pos) ||
      (BattleField.onBridge(unit.pos) && BattleField.onBridge(target.pos));
  if (canEngage && unit.pos.distanceTo(target.pos) <= unit.range) {
    unit.state = EntityState.attacking;
    return;
  }
  unit.state = EntityState.moving;
  if (unit.moveSpeedPerTick <= 0) return;
  final goal = moveGoal(unit, target);
  final dir = (goal - unit.pos).normalized();
  unit.facing = dir;
  var next = unit.pos + dir.scale(unit.moveSpeedPerTick);
  // 건너는 중(목표와 반대편)이고 강 띠 안이면 x를 다리 폭으로 클램프
  if (!BattleField.sameSide(next, target.pos) && BattleField.inRiverBand(next)) {
    next = Vec2(BattleField.clampToNearestBridge(next.x), next.y);
  }
  unit.pos = next;
}
