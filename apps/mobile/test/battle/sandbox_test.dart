import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/sandbox_config.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(int cost) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: 40,
            health: 60,
            speed: 30,
            special: 10,
            cost: cost)
    ]);

int _meUnits(BattleSim s) =>
    s.state.entities.where((e) => !e.isStructure && e.owner.name == 'me').length;

void main() {
  test('infiniteEnergy: energy<cost여도 배치 성공(off는 거부) + 0-클램프', () {
    int drained(bool inf) {
      final s = BattleSim(
          meDeck: _deck(3),
          aiDeck: _deck(3),
          seed: 1,
          sandbox: SandboxConfig(infiniteEnergy: inf));
      for (var i = 0; i < 3; i++) {
        // energyStart=5, cost3: 1회만 가능(기본)
        s.applyInput(DeployInput(
            cardId: s.state.meHand.first,
            pos: const Vec2(180, 400),
            tick: s.state.tick));
        s.tick();
      }
      expect(s.state.meEnergy, greaterThanOrEqualTo(0)); // 0-클램프(음수 없음)
      return _meUnits(s);
    }

    expect(drained(true), greaterThan(drained(false))); // 무한이 더 많이 배치
  });

  test('infiniteEnergy는 me만 — AI는 여전히 에너지 게이트(owner 스코프, 요구①)', () {
    int aiDrained(bool inf) {
      final s = BattleSim(
          meDeck: _deck(3),
          aiDeck: _deck(3),
          seed: 1,
          sandbox: SandboxConfig(infiniteEnergy: inf));
      for (var i = 0; i < 3; i++) {
        // ai energyStart=5, cost3: me-only 스코프면 AI는 게이트 유지 → 1회만
        s.deployAi(DeployInput(
            cardId: s.state.aiHand.first,
            pos: const Vec2(180, 240), // ai 절반(y < riverY)
            tick: s.state.tick));
        s.tick();
      }
      return s.state.entities
          .where((e) => !e.isStructure && e.owner.name == 'ai')
          .length;
    }

    // me-only면 AI 경로는 flag 무관(byte-identical) → on==off. 대칭 버그면 on>off로 실패.
    expect(aiDrained(true), aiDrained(false));
  });

  test('towerHpMultiplier: 타워 maxHp 배수(기본 1.0=현행)', () {
    double kingHp(double m) {
      final s = BattleSim(
          meDeck: _deck(1),
          aiDeck: _deck(1),
          seed: 1,
          sandbox: SandboxConfig(towerHpMultiplier: m));
      return s.state.entities
          .firstWhere((e) => e.isKing && e.owner.name == 'me')
          .maxHp;
    }

    expect(kingHp(1.0), BattleConfig.kingHp.toDouble());
    expect(kingHp(10.0), BattleConfig.kingHp * 10);
  });

  test('unlimitedTime: 타임아웃 지나도 안 끝남(기본은 끝남)', () {
    Object? afterTimeout(bool unlimited) {
      final s = BattleSim(
          meDeck: _deck(1),
          aiDeck: _deck(1),
          seed: 1,
          sandbox: SandboxConfig(unlimitedTime: unlimited));
      for (var i = 0; i <= BattleConfig.matchDurationTicks; i++) {
        s.tick();
      }
      return s.result;
    }

    expect(afterTimeout(false), isNotNull); // 기본: 타임아웃 종료
    expect(afterTimeout(true), isNull); // 무제한: 안 끝남
  });

  test('active: 오버라이드 하나라도 켜지면 true, 기본은 false', () {
    expect(const SandboxConfig().active, isFalse);
    expect(const SandboxConfig(infiniteEnergy: true).active, isTrue);
    expect(const SandboxConfig(towerHpMultiplier: 10).active, isTrue);
    expect(const SandboxConfig(unlimitedTime: true).active, isTrue);
  });
}
