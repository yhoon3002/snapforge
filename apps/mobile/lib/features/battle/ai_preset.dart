import '../../data/mock/mock_data.dart';
import 'sim/unit_spec.dart';
import 'unit_adapter.dart';

/// 결정적 AI 덱: 헤비 중심 아키타입 1+2+4+5+6+6+7+9 = 예산 40(=kDeckBudgetMax 경계 실증).
/// 명시4 재산정(2026-07-28)로 뒤 8장(52·신 상한 초과)에서 재시드 — 기본 덱 37 vs 40(Δ3, 비대칭 해소).
/// 효과 트리오(oc-06 healAura·oc-07 explode·oc-08 shield)는 양 덱 등장 유지, 윈컨 oc-12(9코).
const _aiDeckIds = [
  'oc-03', 'oc-11', 'oc-02', 'oc-06', 'oc-05', 'oc-08', 'oc-07', 'oc-12',
];

DeckSpec aiPresetDeck() => toDeckSpec([
      for (final id in _aiDeckIds)
        mockCollection.firstWhere((c) => c.id == id),
    ]);
