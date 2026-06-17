import 'battle_config.dart';
import 'battle_field.dart';
import 'entity.dart';

/// 비구조 유닛의 타깃 획득(설계 §6).
/// 1) 같은 레인 전방 적 유닛 중 aggro 내 최근접. 없으면
/// 2) 자기 레인 적 구조물(레인타워 생존 시, 아니면 킹).
Entity? acquireTarget(Entity unit, List<Entity> all) {
  if (unit.isStructure) return _structureTarget(unit, all);

  final enemy = BattleField.enemyOf(unit.owner);
  final enemyKing = BattleField.kingPos(enemy);
  final myGoalDist = unit.pos.distanceTo(enemyKing);

  Entity? mob;
  var best = double.infinity;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive || e.isStructure) continue;
    if (e.lane != unit.lane) continue; // 레인 스코프
    if (e.pos.distanceTo(enemyKing) > myGoalDist) continue; // 전방만
    final d = unit.pos.distanceTo(e.pos);
    if (d <= BattleConfig.aggroRadius && d < best) {
      best = d;
      mob = e;
    }
  }
  if (mob != null) return mob;

  // 구조물 폴백: 같은 레인 적 레인타워 → 없으면 적 킹
  Entity? laneTower;
  Entity? king;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive || !e.isStructure) continue;
    if (e.isKing) {
      king = e;
    } else if (e.lane == unit.lane) {
      laneTower = e;
    }
  }
  return laneTower ?? king;
}

/// 구조물(타워)의 타깃: 사거리 내 2D 최근접 적(레인 무관).
Entity? _structureTarget(Entity tower, List<Entity> all) {
  final enemy = BattleField.enemyOf(tower.owner);
  Entity? best;
  var bestD = double.infinity;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive) continue;
    final d = tower.pos.distanceTo(e.pos);
    if (d <= tower.range && d < bestD) {
      bestD = d;
      best = e;
    }
  }
  return best;
}

/// 타깃을 향해 한 틱 이동/공격 상태 전이.
/// 사거리 내면 정지+attacking, 밖이면 moving + moveSpeedPerTick 전진.
void stepToward(Entity unit, Entity target) {
  final d = unit.pos.distanceTo(target.pos);
  if (d <= unit.range) {
    unit.state = EntityState.attacking;
    return;
  }
  unit.state = EntityState.moving;
  if (unit.moveSpeedPerTick <= 0) return; // 구조물
  final dir = (target.pos - unit.pos).normalized();
  unit.facing = dir;
  unit.pos = unit.pos + dir.scale(unit.moveSpeedPerTick);
}
