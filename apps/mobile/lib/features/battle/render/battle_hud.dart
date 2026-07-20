import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/game_models.dart';
import '../battle_controller.dart';
import '../sim/battle_config.dart';

/// 전투 HUD(Flutter 오버레이). 에너지·핸드·타이머·크라운.
/// 카드 탭으로 selectedCardId 갱신(상위가 보유). 감당 불가 카드 회색.
/// 샌드박스 무한엘릭서는 sim 게이트만이 아니라 이 탭 게이트도 우회해야 실제로 낼 수 있다.
class BattleHud extends StatelessWidget {
  final BattleController controller;
  final Map<String, OwnedCard> cardLookup;
  final String? selectedCardId;
  final void Function(String cardId) onSelectCard;
  final bool infiniteEnergy; // 샌드박스: 감당불가여도 탭 허용(표시는 유지)

  const BattleHud({
    super.key,
    required this.controller,
    required this.cardLookup,
    required this.selectedCardId,
    required this.onSelectCard,
    this.infiniteEnergy = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final s = controller.state;
        final seconds = (s.timeRemainingTicks / BattleConfig.tickRate).ceil();
        return Column(
          children: [
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('👑 ${s.aiCrowns}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('$seconds s',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('👑 ${s.meCrowns}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            const Spacer(),
            _EnergyBar(energy: s.meEnergy),
            _Hand(
              hand: s.meHand,
              energy: s.meEnergy,
              cardLookup: cardLookup,
              selectedCardId: selectedCardId,
              onSelectCard: onSelectCard,
              infiniteEnergy: infiniteEnergy,
            ),
          ],
        );
      },
    );
  }
}

class _EnergyBar extends StatelessWidget {
  final double energy;
  const _EnergyBar({required this.energy});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: (energy / BattleConfig.energyMax).clamp(0.0, 1.0),
          minHeight: 10,
          backgroundColor: Colors.white.withValues(alpha: 0.1),
          valueColor: const AlwaysStoppedAnimation(AppColors.speed),
        ),
      ),
    );
  }
}

class _Hand extends StatelessWidget {
  final List<String> hand;
  final double energy;
  final Map<String, OwnedCard> cardLookup;
  final String? selectedCardId;
  final void Function(String cardId) onSelectCard;
  final bool infiniteEnergy;

  const _Hand({
    required this.hand,
    required this.energy,
    required this.cardLookup,
    required this.selectedCardId,
    required this.onSelectCard,
    required this.infiniteEnergy,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          children: [
            for (final cardId in hand)
              Expanded(child: _buildCard(context, cardId)),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context, String cardId) {
    final card = cardLookup[cardId];
    final cost = card?.deckCost ?? 0;
    // 무한엘릭서(샌드박스)는 부족해도 탭 허용 — 회색 표시는 유지해 잔량 감각은 보존.
    final affordable = energy >= cost;
    final tappable = affordable || infiniteEnergy;
    final selected = cardId == selectedCardId;
    return Opacity(
      opacity: affordable ? 1.0 : 0.4,
      child: GestureDetector(
        key: Key('hand-card-$cardId'),
        onTap: tappable ? () => onSelectCard(cardId) : null,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          height: 76,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: selected ? AppColors.gold : Colors.white.withValues(alpha: 0.1),
                width: selected ? 2 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (card?.artBytes != null)
                SizedBox(
                    height: 40,
                    child:
                        Image.memory(card!.artBytes!, fit: BoxFit.contain))
              else
                Icon(card?.icon ?? Icons.help_outline,
                    color: card == null
                        ? Colors.white
                        : colorForElement(card.element)),
              const SizedBox(height: 4),
              Text('$cost',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}
