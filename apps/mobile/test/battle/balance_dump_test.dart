import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/combat.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart'; // Owner
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/data/models/attack_type.dart';
import 'package:snapforge/data/models/game_models.dart' show costFromStats;

// ⚠️ 밸런스 진단 하니스 — 골든/회귀 테스트 아님.
// 실제 Entity.unit 케이던스 + damageFor로 그라운드트루스 몇방/DPS 계산 후 print 덤프.
// 구체값 단언 없음(BattleConfig 튜닝 시 값이 바뀌는 게 정상) — 다음 밸런스 패스마다
// 재실행해 매트릭스가 CR 타깃(유닛 3~6방·lane 6~10방)에 드는지 육안 확인하는 도구.
// 로스터 = ai_preset(mockCollection.sublist(4)) 8장, 전부 melee(range=22).

class _U {
  final String name;
  final CardElement el;
  final int atk, hp, spd, spc;
  final EffectId eff;
  const _U(this.name, this.el, this.atk, this.hp, this.spd, this.spc, this.eff);
}

const _roster = <_U>[
  _U('가위', CardElement.metal, 40, 20, 24, 16, EffectId.none),
  _U('물병', CardElement.liquid, 20, 44, 18, 18, EffectId.healAura),
  _U('배터리', CardElement.electronic, 18, 24, 24, 34, EffectId.explode),
  _U('화분', CardElement.organic, 22, 38, 20, 20, EffectId.shield),
  _U('손거울', CardElement.mineral, 20, 26, 22, 32, EffectId.none),
  _U('방패', CardElement.metal, 26, 40, 16, 18, EffectId.none),
  _U('안경', CardElement.mineral, 24, 24, 28, 24, EffectId.none),
  _U('자물쇠', CardElement.metal, 28, 30, 22, 20, EffectId.none),
];

String _elAb(CardElement e) => switch (e) {
      CardElement.metal => '금',
      CardElement.organic => '유',
      CardElement.liquid => '액',
      CardElement.electronic => '전',
      CardElement.mineral => '광',
    };

Entity _mk(_U u) => Entity.unit(
    id: 1,
    owner: Owner.me,
    spec: UnitSpec(
        cardId: u.name,
        element: u.el,
        attack: u.atk,
        health: u.hp,
        speed: u.spd,
        special: u.spc,
        cost: costFromStats(u.atk, u.hp, u.spd, u.spc, u.eff),
        effect: u.eff,
        attackType: AttackType.melee),
    pos: const Vec2(0, 0));

String _pad(String s, int w) {
  // 한글 폭 보정(한글 2, 그 외 1)
  final width = s.runes.fold<int>(0, (a, r) => a + (r > 0x2000 ? 2 : 1));
  return s + ' ' * (w - width).clamp(0, 99);
}

void main() {
  test('BALANCE DUMP — 밸런스 진단 하니스(골든 아님)', () {
    final es = _roster.map(_mk).toList();
    final b = StringBuffer();
    b.writeln('\n================ 밸런스 덤프 (tickRate=30) ================');

    // §A 유닛 프로필: cost·스탯합·DPS(중립)·유효HP·자기상대 몇방
    b.writeln('\n[A] 유닛 프로필  (DPS=중립, TTKself=자기와 동일유닛 처치 초)');
    b.writeln(_pad('유닛', 8) +
        _pad('원소', 5) +
        _pad('atk/hp/spd/spc', 16) +
        _pad('eff', 9) +
        _pad('cost', 5) +
        _pad('합', 5) +
        _pad('int', 4) +
        _pad('DPS', 7) +
        _pad('TTKself', 8));
    for (var i = 0; i < es.length; i++) {
      final u = _roster[i];
      final e = es[i];
      final dps = e.attackDamage * BattleConfig.tickRate / e.attackIntervalTicks;
      final shotsSelf = (e.maxHp / e.attackDamage).ceil(); // 중립(자기 원소=1.0)
      final ttkSelf = shotsSelf * e.attackIntervalTicks / BattleConfig.tickRate;
      b.writeln(_pad(u.name, 8) +
          _pad(_elAb(u.el), 5) +
          _pad('${u.atk}/${u.hp}/${u.spd}/${u.spc}', 16) +
          _pad(u.eff.name, 9) +
          _pad('${costFromStats(u.atk, u.hp, u.spd, u.spc, u.eff)}', 5) +
          _pad('${u.atk + u.hp + u.spd + u.spc}', 5) +
          _pad('${e.attackIntervalTicks}', 4) +
          _pad(dps.toStringAsFixed(1), 7) +
          _pad('$shotsSelf방 ${ttkSelf.toStringAsFixed(1)}s', 8));
    }

    // §B 유닛 vs 유닛 몇방 매트릭스 (행=공격자, 열=방어자, 값=처치 타수)
    b.writeln('\n[B] 유닛 vs 유닛 — 몇 방에 처치  (행 공격→열 방어, ★상성우위 ▽열위)');
    b.write(_pad('공\\방', 8));
    for (final u in _roster) {
      b.write(_pad(u.name, 6));
    }
    b.writeln();
    for (var a = 0; a < es.length; a++) {
      b.write(_pad(_roster[a].name, 8));
      for (var d = 0; d < es.length; d++) {
        if (a == d) {
          b.write(_pad('·', 6));
          continue;
        }
        final dmg = damageFor(es[a], es[d]);
        final shots = (es[d].maxHp / dmg).ceil();
        final mult = elementMultiplier(es[a].element, es[d].element);
        final tag = mult > 1.0 ? '★' : (mult < 1.0 ? '▽' : '');
        b.write(_pad('$shots$tag', 6));
      }
      b.writeln();
    }

    // §C 타워 매치업 (유닛→타워 몇방·초 / 타워→유닛 몇방)
    b.writeln('\n[C] 타워 매치업  (king hp${BattleConfig.kingHp.toInt()} atk${BattleConfig.kingAttack.toInt()} '
        'int${BattleConfig.kingAttackIntervalTicks} / lane hp${BattleConfig.laneTowerHp.toInt()} '
        'atk${BattleConfig.laneTowerAttack.toInt()} int${BattleConfig.laneTowerAttackIntervalTicks}, 원소=금속)');
    b.writeln(_pad('유닛', 8) +
        _pad('→king', 12) +
        _pad('→lane', 12) +
        _pad('king→', 7) +
        _pad('lane→', 7));
    for (var i = 0; i < es.length; i++) {
      final e = es[i];
      // 유닛 → 타워(금속)
      final dmgToTower = e.attackDamage *
          elementMultiplier(e.element, CardElement.metal);
      final sKing = (BattleConfig.kingHp / dmgToTower).ceil();
      final sLane = (BattleConfig.laneTowerHp / dmgToTower).ceil();
      final tKing = sKing * e.attackIntervalTicks / BattleConfig.tickRate;
      final tLane = sLane * e.attackIntervalTicks / BattleConfig.tickRate;
      // 타워(금속) → 유닛
      final dmgKing =
          BattleConfig.kingAttack * elementMultiplier(CardElement.metal, e.element);
      final dmgLane = BattleConfig.laneTowerAttack *
          elementMultiplier(CardElement.metal, e.element);
      final kToU = (e.maxHp / dmgKing).ceil();
      final lToU = (e.maxHp / dmgLane).ceil();
      b.writeln(_pad(_roster[i].name, 8) +
          _pad('$sKing방 ${tKing.toStringAsFixed(1)}s', 12) +
          _pad('$sLane방 ${tLane.toStringAsFixed(1)}s', 12) +
          _pad('$kToU방', 7) +
          _pad('$lToU방', 7));
    }

    // §D 효과 DPS/버스트 (special 스케일) vs 유닛 DPS 중앙값
    final dpsList = [
      for (final e in es) e.attackDamage * BattleConfig.tickRate / e.attackIntervalTicks
    ]..sort();
    final medDps = dpsList[dpsList.length ~/ 2];
    final hpList = [for (final e in es) e.maxHp]..sort();
    final medHp = hpList[hpList.length ~/ 2];
    b.writeln('\n[D] 효과 세기 (special 스케일) vs 유닛 DPS 중앙값=${medDps.toStringAsFixed(1)}'
        ' · maxHp 중앙값=${medHp.toStringAsFixed(0)}(×${BattleConfig.unitHpScale} 반영)');
    // healAura=물병(spc18), explode=배터리(spc34), shield=화분(spc20). K는 config 상수.
    const healPerSec = 18 * 0.6; // special*healPerSecK(0.6)
    const explodeBurst = 34 * 1.2; // special*explodeDamageK(1.2) 중립
    const shieldHp = 20 * 2.0; // special*shieldK(2.0)
    b.writeln('  healAura(물병 spc18): ${healPerSec.toStringAsFixed(1)} HP/s '
        '(유닛DPS의 ${(healPerSec / medDps * 100).toStringAsFixed(0)}% · '
        '중앙HP 완충 ${(medHp / healPerSec).toStringAsFixed(1)}s)');
    b.writeln('  explode(배터리 spc34): ${explodeBurst.toStringAsFixed(1)} 즉발 AoE(반경45)');
    b.writeln('  shield(화분 spc20):    ${shieldHp.toStringAsFixed(1)} 흡수 실드');
    b.writeln('\n=========================================================\n');

    // ignore: avoid_print
    print(b.toString());
  });
}
