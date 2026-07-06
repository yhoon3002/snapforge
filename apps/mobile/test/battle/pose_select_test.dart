import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/attack_type.dart';
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/features/battle/render/pose_select.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

EntitySnapshot _entity({required bool isStructure, required AttackType attackType}) =>
    EntitySnapshot(
      id: 1,
      cardId: 'c1',
      owner: Owner.me,
      pos: const Vec2(0, 0),
      hp: 10,
      maxHp: 10,
      state: 'idle',
      element: CardElement.metal,
      isStructure: isStructure,
      isKing: false,
      facing: const Vec2(1, 0),
      attackType: attackType,
    );

void main() {
  group('firesProjectile (투사체 발사 판정)', () {
    test('구조물 → true(기존 투사체 유지)', () {
      final e = _entity(isStructure: true, attackType: AttackType.melee);
      expect(firesProjectile(e), isTrue);
    });

    test('원거리 유닛 → true(투사체 재사용, no-lunge)', () {
      final e = _entity(isStructure: false, attackType: AttackType.ranged);
      expect(firesProjectile(e), isTrue);
    });

    test('근접 유닛 → false(strike 잽 유지)', () {
      final e = _entity(isStructure: false, attackType: AttackType.melee);
      expect(firesProjectile(e), isFalse);
    });
  });

  group('walkFrameOn (2프레임 워크사이클)', () {
    const iv = 0.2;

    test('정지면 항상 idle 프레임(false)', () {
      expect(walkFrameOn(moving: false, hasWalk: true, elapsed: 999, interval: iv),
          isFalse);
    });

    test('walk 없으면 false', () {
      expect(walkFrameOn(moving: true, hasWalk: false, elapsed: 999, interval: iv),
          isFalse);
    });

    test('interval<=0 방어 → false(0 나눗셈 회피)', () {
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 1, interval: 0),
          isFalse);
    });

    test('이동+walk: interval마다 idle↔walk 교대', () {
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.0, interval: iv),
          isFalse); // 프레임0 = idle
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.25, interval: iv),
          isTrue); // 프레임1 = walk
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.45, interval: iv),
          isFalse); // 프레임2 = idle
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.65, interval: iv),
          isTrue); // 프레임3 = walk
    });

    test('phaseOffset로 유닛별 교대 시점 어긋남(군무 방지)', () {
      final a = walkFrameOn(
          moving: true, hasWalk: true, elapsed: 0.0, interval: iv, phaseOffset: 0);
      final b = walkFrameOn(
          moving: true, hasWalk: true, elapsed: 0.0, interval: iv, phaseOffset: 1);
      expect(a, isFalse); // floor(0)=짝수
      expect(b, isTrue); // floor(1)=홀수 → 같은 시각 다른 프레임
    });
  });

  group('attackPoseOn (attack 포즈 스왑 판정)', () {
    test('active && hasAttack → true', () {
      expect(attackPoseOn(active: true, hasAttack: true), isTrue);
    });

    test('active만 → false(attack 아트 없음)', () {
      expect(attackPoseOn(active: true, hasAttack: false), isFalse);
    });

    test('hasAttack만 → false(창 밖)', () {
      expect(attackPoseOn(active: false, hasAttack: true), isFalse);
    });

    test('둘 다 false → false', () {
      expect(attackPoseOn(active: false, hasAttack: false), isFalse);
    });
  });
}
