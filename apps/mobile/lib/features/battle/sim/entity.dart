import 'dart:math' as math;

import '../../../data/models/attack_type.dart';
import '../../../data/models/card_element.dart';
import 'battle_config.dart';
import 'battle_field.dart';
import 'unit_spec.dart';
import 'vec2.dart';

enum EntityState { moving, attacking, dying }

/// 시뮬 엔티티(가변). 유닛/구조물 공용. 전투 파생값은 생성 시 계산해 저장.
class Entity {
  final int id;
  final Owner owner;
  final String cardId;
  final CardElement element;
  final bool isStructure;
  final bool isKing;
  final EffectId effect;
  final AttackType attackType; // 병종(사거리 확장 v1). 읽기전용, range 파생에만 사용.

  // 전투 파생값(불변)
  final double maxHp;
  final double attackDamage;
  final double range;
  final int attackIntervalTicks;
  final double moveSpeedPerTick; // 구조물=0

  // 가변 상태
  Vec2 pos;
  double hp;
  EntityState state;
  int? targetId;
  int attackCooldownTicks;
  Vec2 facing;
  final int special; // 효과 세기 스케일 입력(0~100 예산 축)
  double shieldHp = 0; // 흡수 실드(shield 효과)

  Entity._({
    required this.id,
    required this.owner,
    required this.cardId,
    required this.element,
    required this.isStructure,
    required this.isKing,
    required this.effect,
    required this.attackType,
    required this.maxHp,
    required this.attackDamage,
    required this.range,
    required this.attackIntervalTicks,
    required this.moveSpeedPerTick,
    required this.pos,
    required this.hp,
    required this.state,
    required this.facing,
    required this.special,
  })  : targetId = null,
        attackCooldownTicks = 0;

  factory Entity.unit({
    required int id,
    required Owner owner,
    required UnitSpec spec,
    required Vec2 pos,
  }) {
    final interval = math.max(
        1,
        (BattleConfig.atkBaseSeconds /
                (1 + spec.speed / BattleConfig.atkSpeedK) *
                BattleConfig.tickRate)
            .round());
    return Entity._(
      id: id,
      owner: owner,
      cardId: spec.cardId,
      element: spec.element,
      isStructure: false,
      isKing: false,
      effect: spec.effect,
      attackType: spec.attackType,
      maxHp: spec.health.toDouble() * BattleConfig.unitHpScale,
      attackDamage: spec.attack.toDouble(),
      range: spec.attackType == AttackType.ranged
          ? BattleConfig.rangedAttackRange
          : BattleConfig.unitAttackRange,
      attackIntervalTicks: interval,
      moveSpeedPerTick:
          (BattleConfig.moveBase + BattleConfig.moveK * spec.speed) /
              BattleConfig.tickRate,
      pos: pos,
      hp: spec.health.toDouble() * BattleConfig.unitHpScale,
      state: EntityState.moving,
      facing: owner == Owner.me ? const Vec2(0, -1) : const Vec2(0, 1),
      special: spec.special,
    );
  }

  factory Entity.structure({required int id, required TowerSpec spec}) {
    return Entity._(
      id: id,
      owner: spec.owner,
      cardId: spec.isKing ? 'king' : 'tower',
      element: CardElement.metal, // 타워 기본 원소(튜닝 대상)
      isStructure: true,
      isKing: spec.isKing,
      effect: EffectId.none,
      attackType: AttackType.melee, // 구조물 range 경로 무변경(참고용 기본값)
      maxHp: spec.hp,
      attackDamage: spec.attack,
      range: spec.range,
      attackIntervalTicks: spec.attackIntervalTicks,
      moveSpeedPerTick: 0,
      pos: spec.pos,
      hp: spec.hp,
      state: EntityState.attacking,
      facing: const Vec2(0, 0),
      special: 0,
    );
  }

  bool get isAlive => hp > 0;
}
