import 'battle_config.dart';
import 'vec2.dart';

enum Owner { me, ai }

enum Lane { left, center, right }

/// 타워 스폰 명세(BattleSim 초기화 시 구조물 엔티티 생성에 사용).
class TowerSpec {
  final Owner owner;
  final bool isKing;
  final Lane? lane; // 킹은 null
  final Vec2 pos;
  final double hp;
  final double attack;
  final double range;
  final int attackIntervalTicks;
  const TowerSpec({
    required this.owner,
    required this.isKing,
    required this.lane,
    required this.pos,
    required this.hp,
    required this.attack,
    required this.range,
    required this.attackIntervalTicks,
  });
}

/// 필드 기하·타워·레인 helper. 순수 정적 함수.
class BattleField {
  static double laneCenterX(Lane lane) => BattleConfig.laneX[lane.index];

  static Owner enemyOf(Owner o) => o == Owner.me ? Owner.ai : Owner.me;

  /// me는 강 이남(y>river), ai는 강 이북(y<river)에만 배치 가능.
  static bool inDeployZone(Owner o, Vec2 pos) => o == Owner.me
      ? pos.y > BattleConfig.riverY
      : pos.y < BattleConfig.riverY;

  /// 기본 스폰 위치(lane 중앙, 강 바로 뒤). depthY 지정 시 그 y.
  static Vec2 spawnPos(Owner o, Lane lane, {double? depthY}) => Vec2(
        laneCenterX(lane),
        depthY ?? (o == Owner.me ? BattleConfig.meSpawnY : BattleConfig.aiSpawnY),
      );

  static double _kingY(Owner o) =>
      o == Owner.ai ? 48 : BattleConfig.fieldH - 48;
  static double _laneTowerY(Owner o) =>
      o == Owner.ai ? 192 : BattleConfig.fieldH - 192;

  static Vec2 kingPos(Owner o) => Vec2(BattleConfig.laneX[1], _kingY(o));
  static Vec2 laneTowerPos(Owner o, Lane lane) =>
      Vec2(laneCenterX(lane), _laneTowerY(o));

  static List<TowerSpec> towersFor(Owner o) => [
        TowerSpec(
          owner: o,
          isKing: true,
          lane: null,
          pos: kingPos(o),
          hp: BattleConfig.kingHp,
          attack: BattleConfig.kingAttack,
          range: BattleConfig.kingRange,
          attackIntervalTicks: BattleConfig.kingAttackIntervalTicks,
        ),
        for (final lane in [Lane.left, Lane.right])
          TowerSpec(
            owner: o,
            isKing: false,
            lane: lane,
            pos: laneTowerPos(o, lane),
            hp: BattleConfig.laneTowerHp,
            attack: BattleConfig.laneTowerAttack,
            range: BattleConfig.laneTowerRange,
            attackIntervalTicks: BattleConfig.laneTowerAttackIntervalTicks,
          ),
      ];

  /// 레인 폴리라인(렌더/디버그용). 시뮬 이동은 구조물 타깃 순서로 실현(설계 §6 구현 노트).
  /// o가 적 킹으로 향하는 정점들: 좌/우=[적 레인타워, 적 킹], 중앙=[적 킹].
  static List<Vec2> laneWaypoints(Owner o, Lane lane) {
    final e = enemyOf(o);
    if (lane == Lane.center) return [kingPos(e)];
    return [laneTowerPos(e, lane), kingPos(e)];
  }
}
