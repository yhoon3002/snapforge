import '../../../data/models/card_element.dart';
import 'entity.dart';

/// 1회 타격 피해 = 공격 × 타입 상성 배수.
double damageFor(Entity attacker, Entity defender) =>
    attacker.attackDamage * elementMultiplier(attacker.element, defender.element);

/// 피해 적용(실드 우선 흡수 → hp). 방어자 사망 시 dying + true.
/// combat·explode AoE 공통 진입점(실드 보편 적용).
bool applyDamage(Entity defender, double amount) {
  var dmg = amount;
  if (defender.shieldHp > 0) {
    final absorbed = dmg < defender.shieldHp ? dmg : defender.shieldHp;
    defender.shieldHp -= absorbed;
    dmg -= absorbed;
  }
  if (dmg <= 0) return false;
  defender.hp -= dmg;
  if (defender.hp <= 0) {
    defender.hp = 0;
    defender.state = EntityState.dying;
    return true;
  }
  return false;
}

/// 공격 = 상성 피해를 applyDamage로.
bool applyAttack(Entity attacker, Entity defender) =>
    applyDamage(defender, damageFor(attacker, defender));
