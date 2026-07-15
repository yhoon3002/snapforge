import 'battle_config.dart';
import 'vec2.dart';

enum Owner { me, ai }

/// 타워 스폰 명세(BattleSim 초기화 시 구조물 엔티티 생성). 좌/우는 위치(pos)일 뿐.
class TowerSpec {
  final Owner owner;
  final bool isKing;
  final Vec2 pos;
  final double hp;
  final double attack;
  final double range;
  final int attackIntervalTicks;
  const TowerSpec({
    required this.owner,
    required this.isKing,
    required this.pos,
    required this.hp,
    required this.attack,
    required this.range,
    required this.attackIntervalTicks,
  });
}

/// 필드 기하·강·다리 helper. 순수 정적 함수. (config 불변 — 강/다리 상수는 여기 const)
class BattleField {
  // 강 띠 반높이 / 다리 반폭 / 다리 중심 x (좌·우, 타워 x와 정렬)
  static const double riverHalf = 24;
  static const double bridgeHalfWidth = 28;
  static const List<double> bridgesX = [72, 288];

  static Owner enemyOf(Owner o) => o == Owner.me ? Owner.ai : Owner.me;

  /// me는 강 이남(y>river), ai는 강 이북(y<river). x는 자유(필드 범위는 호출측 클램프).
  static bool inDeployZone(Owner o, Vec2 pos) => o == Owner.me
      ? pos.y > BattleConfig.riverY
      : pos.y < BattleConfig.riverY;

  /// 강 같은 편인가(둘 다 강 위 또는 둘 다 아래). y==river는 위쪽(ai) 편으로 취급.
  static bool sameSide(Vec2 a, Vec2 b) =>
      (a.y < BattleConfig.riverY) == (b.y < BattleConfig.riverY);

  /// 강 띠 안인가.
  static bool inRiverBand(Vec2 p) =>
      (p.y - BattleConfig.riverY).abs() <= riverHalf;

  /// 가장 가까운 다리 중심 x(동률은 작은 x=왼쪽).
  static double nearestBridgeX(double x) {
    var best = bridgesX.first;
    var bestD = (x - best).abs();
    for (final b in bridgesX) {
      final d = (x - b).abs();
      if (d < bestD) {
        bestD = d;
        best = b;
      }
    }
    return best;
  }

  /// 어떤 다리의 폭(±bridgeHalfWidth) 안인가.
  static bool nearBridgeX(double x) {
    for (final b in bridgesX) {
      if ((x - b).abs() <= bridgeHalfWidth) return true;
    }
    return false;
  }

  /// x를 가장 가까운 다리 폭으로 클램프.
  static double clampToNearestBridge(double x) {
    final b = nearestBridgeX(x);
    return x.clamp(b - bridgeHalfWidth, b + bridgeHalfWidth);
  }

  /// 다리 위(강 띠 ∩ 다리 폭). 교전-존 우회 판정(다리 국소).
  static bool onBridge(Vec2 p) => inRiverBand(p) && nearBridgeX(p.x);

  /// 교전 가능: 같은 편 또는 둘 다 다리 위. stepToward(교전 상태)와 battle_sim(데미지 적용)이
  /// 공유 — 두 게이트 조건을 단일화(리터럴 중복 = 반쪽-fix 구조적 원인 제거).
  static bool canEngage(Vec2 a, Vec2 b) => sameSide(a, b) || (onBridge(a) && onBridge(b));

  static double _kingY(Owner o) =>
      o == Owner.ai ? 48 : BattleConfig.fieldH - 48;
  static double _towerY(Owner o) =>
      o == Owner.ai ? 192 : BattleConfig.fieldH - 192;

  static Vec2 kingPos(Owner o) => Vec2(BattleConfig.fieldW / 2, _kingY(o));

  static List<TowerSpec> towersFor(Owner o, {double towerHpMultiplier = 1.0}) => [
        TowerSpec(
          owner: o,
          isKing: true,
          pos: kingPos(o),
          hp: BattleConfig.kingHp * towerHpMultiplier,
          attack: BattleConfig.kingAttack,
          range: BattleConfig.kingRange,
          attackIntervalTicks: BattleConfig.kingAttackIntervalTicks,
        ),
        for (final bx in bridgesX)
          TowerSpec(
            owner: o,
            isKing: false,
            pos: Vec2(bx, _towerY(o)),
            hp: BattleConfig.laneTowerHp * towerHpMultiplier,
            attack: BattleConfig.laneTowerAttack,
            range: BattleConfig.laneTowerRange,
            attackIntervalTicks: BattleConfig.laneTowerAttackIntervalTicks,
          ),
      ];
}
