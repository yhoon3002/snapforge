import '../../data/models/game_models.dart';

/// 덱 카드들의 코스트 합계.
int deckBudget(List<OwnedCard> cards) =>
    cards.fold(0, (sum, c) => sum + c.deckCost);

/// 정확히 8장 + 예산 상한 이내일 때만 저장 가능.
bool canSaveDeck(List<OwnedCard> cards) =>
    cards.length == kMaxDeckSize && deckBudget(cards) <= kDeckBudgetMax;

/// 저장 불가 사유(없으면 null = 저장 가능). `canSaveDeck`와 동일 게이트.
String? deckSaveBlockReason(List<OwnedCard> cards) {
  if (cards.length != kMaxDeckSize) {
    final remaining = kMaxDeckSize - cards.length;
    if (remaining > 0) return '$kMaxDeckSize장을 채우세요 ($remaining장 남음)';
    return '$kMaxDeckSize장을 초과했습니다'; // UI는 8장 상한을 걸지만 방어적으로 일치 유지
  }
  final over = deckBudget(cards) - kDeckBudgetMax;
  if (over > 0) return '예산 초과 $over';
  return null;
}

/// 후보 카드를 추가하면 예산 상한을 넘는가.
bool wouldExceedBudget(List<OwnedCard> draft, OwnedCard candidate) =>
    deckBudget(draft) + candidate.deckCost > kDeckBudgetMax;

/// 피커에서 이 카드를 담을 수 없는 사유(담을 수 있으면 null). 우선순위: selected>모션>슬롯>예산.
/// 이미 담긴 카드(selected)는 항상 제거 가능 → null.
String? pickerBlockReason(OwnedCard c, List<OwnedCard> draft,
    {required bool selected}) {
  if (selected) return null;
  if (!equipReady(c)) return '모션 준비 중이에요 — 완성되면 편성할 수 있어요';
  if (draft.length >= kMaxDeckSize) return '덱이 가득 찼어요 (최대 $kMaxDeckSize장)';
  if (wouldExceedBudget(draft, c)) return '덱 예산을 초과해요';
  return null;
}

/// 전투 진입용 덱 필터 결과: 완성 카드(kept)만 전투에 넘기고, 제외 수를 안내.
class BattleDeckResult {
  final List<OwnedCard> kept; // equipReady 카드만
  final int excludedCount; // 준비 중이라 빠진 수
  const BattleDeckResult(this.kept, this.excludedCount);
  bool get playable => kept.length >= kMinBattleDeckSize;
}

/// 활성 덱에서 미완성(비-equipReady) 카드를 제외. deckStore는 변형하지 않음(호출측이 kept만 사용).
BattleDeckResult battleDeckFrom(List<OwnedCard> active) {
  final kept = active.where(equipReady).toList(growable: false);
  return BattleDeckResult(kept, active.length - kept.length);
}
