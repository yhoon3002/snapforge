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
        final total = dist < 1e-6 ? uu : (uu - dist); // 겹침 해소 총량
        if (aAnchor != bAnchor) {
          // 정확히 한쪽만 attacking → 소프트 앵커 + 접선 슬라이드
          _slideYield(aAnchor ? a : b, aAnchor ? b : a, total);
          continue;
        }
        // 둘 다 moving 또는 둘 다 attacking → 현행 y-축 대칭(무변경)
        if (dist < 1e-6) {
          final s = a.owner == Owner.me ? 1.0 : -1.0;
          a.pos = Vec2(a.pos.x, a.pos.y + s * uu / 2);
          b.pos = Vec2(b.pos.x, b.pos.y - s * uu / 2);
        } else {
          final push = (uu - dist) / 2;
          final bDir = a.pos.y <= b.pos.y ? 1.0 : -1.0;
          a.pos = Vec2(a.pos.x, a.pos.y - bDir * push);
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

/// 소프트 앵커 + 접선 슬라이드. 앵커=소량(radial back), mover=목표 향해 앵커를 돌아가는
/// 접선으로 전량. total=겹침 해소량(uu-dist, 완전겹침이면 uu).
/// ⚠️ mover.facing 무변경(변위만 접선, 의도 불변) — pos만 씀.
void _slideYield(Entity anchor, Entity mover, double total) {
  const r = BattleConfig.kAnchorSoftRatio;
  const k = BattleConfig.kSlideStrength;
  var radial = mover.pos - anchor.pos; // anchor→mover(밀어내기)
  radial = radial.length < 1e-6 ? const Vec2(0, 1) : radial.normalized();
  final t1 = Vec2(-radial.y, radial.x);
  final t2 = Vec2(radial.y, -radial.x);
  final f = mover.facing;
  final dot = t1.x * f.x + t1.y * f.y; // Vec2에 dot 없음 — 수동
  final tangent = dot.abs() < 1e-9
      ? (mover.id.isEven ? t1 : t2) // facing⊥radial → id tie-break(결정적)
      : (dot > 0 ? t1 : t2); // facing 쪽으로 돎
  var dir = radial.scale(1 - k) + tangent.scale(k);
  dir = dir.length < 1e-6 ? radial : dir.normalized();
  anchor.pos = anchor.pos + radial.scale(-r * total); // 앵커 소량(mover 반대편)
  mover.pos = mover.pos + dir.scale((1 - r) * total); // mover 전량(분리+슬라이드 blend)
}
