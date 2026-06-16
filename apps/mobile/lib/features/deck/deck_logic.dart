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
