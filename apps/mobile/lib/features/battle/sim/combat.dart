import '../../../data/models/card_element.dart';
import 'entity.dart';

/// 1회 타격 피해 = 공격 × 타입 상성 배수.
double damageFor(Entity attacker, Entity defender) =>
    attacker.attackDamage * elementMultiplier(attacker.element, defender.element);

/// 피해 적용. 방어자 사망 시 dying 처리 + true 반환.
bool applyAttack(Entity attacker, Entity defender) {
  defender.hp -= damageFor(attacker, defender);
  if (defender.hp <= 0) {
    defender.hp = 0;
    defender.state = EntityState.dying;
    return true;
  }
  return false;
}
