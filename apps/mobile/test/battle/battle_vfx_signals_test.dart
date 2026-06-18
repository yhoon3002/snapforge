import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

EntitySnapshot _snap(int id,
        {required int cd, int? target, double hp = 100, bool structure = true}) =>
    EntitySnapshot(
      id: id,
      cardId: 't',
      owner: Owner.me,
      pos: const Vec2(0, 0),
      hp: hp,
      maxHp: 100,
      state: 'attacking',
      element: CardElement.metal,
      isStructure: structure,
      isKing: false,
      facing: const Vec2(0, 0),
      targetId: target,
      attackCooldownTicks: cd,
    );

void main() {
  test('attacksBetween: 실제 발사(쿨다운 점프)한 공격자만 — 포커스파이어 과발사 없음', () {
    // A(10),B(20) 둘 다 victim(99) 타깃. A만 0→30 점프(발사), B는 15→14(감소=발사 아님).
    final prev = [_snap(10, cd: 0, target: 99), _snap(20, cd: 15, target: 99)];
    final cur = [_snap(10, cd: 30, target: 99), _snap(20, cd: 14, target: 99)];
    expect(attacksBetween(prev: prev, current: cur),
        [const AttackEvent(10, 99)]); // B 제외
  });

  test('attacksBetween: 이번 틱 스폰(prev 없음)·타깃 없음은 발사 아님', () {
    final prev = [_snap(10, cd: 0, target: 99)];
    final cur = [
      _snap(10, cd: 30, target: null), // 타깃 없음 → 제외
      _snap(77, cd: 30, target: 99), // prev 없음(스폰) → 제외
    ];
    expect(attacksBetween(prev: prev, current: cur), isEmpty);
  });

  test('damageAmountsBetween: hp 하락분만 양수로', () {
    final prev = [_snap(1, cd: 0, hp: 100), _snap(2, cd: 0, hp: 50)];
    final cur = [_snap(1, cd: 0, hp: 80), _snap(2, cd: 0, hp: 50)];
    final d = damageAmountsBetween(prev: prev, current: cur);
    expect(d[1], closeTo(20, 1e-9));
    expect(d.containsKey(2), isFalse); // 무피해 제외
  });

  test('healAmountsBetween: hp 증가분만 양수로', () {
    final prev = [_snap(1, cd: 0, hp: 50), _snap(2, cd: 0, hp: 50)];
    final cur = [_snap(1, cd: 0, hp: 70), _snap(2, cd: 0, hp: 50)];
    final h = healAmountsBetween(prev: prev, current: cur);
    expect(h[1], closeTo(20, 1e-9));
    expect(h.containsKey(2), isFalse); // 무회복 제외
  });
}
