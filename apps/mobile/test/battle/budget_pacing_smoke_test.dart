import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/mock/mock_data.dart';
import 'package:snapforge/features/battle/ai_preset.dart';
import 'package:snapforge/features/battle/sim/ai_commander.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_runner.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';

/// 명시4 재산정(budget 40·energyMax 10) 페이싱 스모크 — 일반 전투 성립 게이트.
///
/// 기본 덱(mockCollection 앞 8장=37) vs 신규 AI 프리셋(40), AiCommander 양측 풀매치.
/// 시드 3개에 대해: ①타임아웃 내 종료 ②비구조 유닛 데미지 교환(교전 성립)
/// ③시드 합산 승부 신호(크라운 ≥1 또는 비무승부 승자) 존재 — 힐/실드 교착으로
/// 전투가 소모전 정체되지 않음을 신 에너지 캡 하에서 확인.

void main() {
  test('풀매치 ×3시드: 타임아웃 내 종료·교전 성립·승부 신호 존재', () {
    var decisiveSignals = 0;
    for (final seed in [11, 22, 33]) {
      final sim = BattleSim(
        meDeck: toDeckSpec(mockCollection.sublist(0, 8)),
        aiDeck: aiPresetDeck(),
        seed: seed,
      );
      final runner = BattleRunner(
        sim: sim,
        meCommander: AiCommander(Owner.me, seed: seed + 1),
        aiCommander: AiCommander(Owner.ai, seed: seed + 2),
      );
      var anyUnitDamage = false;
      var steps = 0;
      // 타임아웃 시 sim이 result를 세팅하므로 duration+여유가 하드캡.
      while (sim.result == null &&
          steps <= BattleConfig.matchDurationTicks + 10) {
        runner.step();
        steps++;
        if (!anyUnitDamage &&
            sim.state.entities.any((e) => !e.isStructure && e.hp < e.maxHp)) {
          anyUnitDamage = true;
        }
      }
      expect(sim.result, isNotNull,
          reason: 'seed $seed: ${BattleConfig.matchDurationTicks}틱 내 미종료');
      expect(anyUnitDamage, isTrue, reason: 'seed $seed: 유닛 교전 데미지 없음');
      final crowns = sim.state.meCrowns + sim.state.aiCrowns;
      if (crowns >= 1 || sim.result!.winner != BattleWinner.draw) {
        decisiveSignals++;
      }
    }
    expect(decisiveSignals, greaterThanOrEqualTo(1),
        reason: '3시드 전부 무크라운 무승부 — 신 페이싱에서 승부가 성립하지 않음(재조정 필요)');
  });
}
