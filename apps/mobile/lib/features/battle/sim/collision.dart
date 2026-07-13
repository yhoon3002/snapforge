import 'battle_config.dart';
import 'battle_field.dart';
import 'entity.dart';
import 'vec2.dart';

/// 결정적 분리 패스(겹침 방지). 이동 후 호출. RNG 없음, id 순.
/// 유닛–유닛 대칭 밀기(다리 위는 y축), 유닛–타워(타워 고정) 밀기, 강 코리도·필드 경계 클램프(물 진입 금지).
void separateEntities(List<Entity> all) {
  final units = [
    for (final e in all)
      if (!e.isStructure && e.isAlive) e
  ]..sort((a, b) => a.id.compareTo(b.id));
  final towers = [
    for (final e in all)
      if (e.isStructure && e.isAlive) e
  ];
  const ur = BattleConfig.unitCollisionRadius;
  const uu = 2 * ur;
  const ut = ur + BattleConfig.towerObstacleRadius;

  for (var iter = 0; iter < BattleConfig.separationIterations; iter++) {
    // 유닛–유닛 (id 오름차순 쌍)
    for (var i = 0; i < units.length; i++) {
      for (var j = i + 1; j < units.length; j++) {
        final a = units[i];
        final b = units[j];
        final delta = b.pos - a.pos;
        final dist = delta.length;
        if (dist >= uu) continue;
        final aAnchor = a.state == EntityState.attacking;
        final bAnchor = b.state == EntityState.attacking;
        if (dist < 1e-6) {
          // 완전 겹침: 항상 y축 분리 — x축 누적 드리프트 방지(유닛은 y 방향으로 이동).
          // me진영(작은 id)은 +y(후방), ai진영은 -y(후방).
          // 한쪽만 attacking이면 그쪽 앵커(불변)·상대가 전량 변위.
          final s = a.owner == Owner.me ? 1.0 : -1.0;
          if (aAnchor && !bAnchor) {
            b.pos = Vec2(b.pos.x, b.pos.y - s * uu);
          } else if (bAnchor && !aAnchor) {
            a.pos = Vec2(a.pos.x, a.pos.y + s * uu);
          } else {
            a.pos = Vec2(a.pos.x, a.pos.y + s * uu / 2);
            b.pos = Vec2(b.pos.x, b.pos.y - s * uu / 2);
          }
          continue;
        }
        final push = (uu - dist) / 2;
        // 다리(강 띠) 또는 비-다리 모두 y축 방향으로 분리.
        // y축 우선 분리: x 드리프트 없이 유닛을 진행 방향으로 줄 세움.
        // b가 밀리는 y 방향(현 대칭과 동일): a가 더 북(작은 y)이면 b는 +y(남)로.
        final bDir = a.pos.y <= b.pos.y ? 1.0 : -1.0;
        if (aAnchor && !bAnchor) {
          b.pos = Vec2(b.pos.x, b.pos.y + bDir * 2 * push); // a 앵커, b 전량
        } else if (bAnchor && !aAnchor) {
          a.pos = Vec2(a.pos.x, a.pos.y - bDir * 2 * push); // b 앵커, a 전량
        } else {
          a.pos = Vec2(a.pos.x, a.pos.y - bDir * push); // 대칭(현행)
          b.pos = Vec2(b.pos.x, b.pos.y + bDir * push);
        }
      }
    }
    // 유닛–타워 (타워 고정 — 유닛만 밀림).
    // 아군 타워: towerObstacleRadius 사용(통과 방지).
    // 적 타워: 해당 타워를 직접 타깃 중인 유닛은 제외(공격 접근 허용); 나머지는 towerObstacleRadius 적용.
    for (final u in units) {
      for (final t in towers) {
        if (t.owner != u.owner && u.targetId == t.id) continue; // 공격 중인 적 타워 스킵
        final delta = u.pos - t.pos;
        final dist = delta.length;
        if (dist >= ut) continue;
        if (dist < 1e-6) {
          u.pos = Vec2(t.pos.x + ut, t.pos.y);
          continue;
        }
        u.pos = t.pos + delta.scale(ut / dist);
      }
    }
    // 강 코리도 + 필드 경계 클램프 (물 진입 금지, 코너컷 일관)
    for (final u in units) {
      var p = u.pos;
      if (BattleField.inRiverBand(p)) {
        p = Vec2(BattleField.clampToNearestBridge(p.x), p.y);
      }
      p = Vec2(p.x.clamp(0.0, BattleConfig.fieldW),
          p.y.clamp(0.0, BattleConfig.fieldH));
      u.pos = p;
    }
  }
}
