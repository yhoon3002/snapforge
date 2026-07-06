import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/game_models.dart';
import '../../shared/card_widgets.dart';

class CardDetailScreen extends StatelessWidget {
  final OwnedCard card;
  const CardDetailScreen({super.key, required this.card});

  @override
  Widget build(BuildContext context) {
    final rarityColor = colorForRarity(card.rarity);
    return Scaffold(
      appBar: AppBar(title: Text(card.name), backgroundColor: AppColors.bg),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: rarityColor.withValues(alpha: 0.7), width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      RarityPill(
                          text: labelForElement(card.element),
                          color: colorForElement(card.element)),
                      AttackTypePill(
                          icon: iconForAttackType(card.attackType),
                          text: labelForAttackType(card.attackType),
                          color: colorForAttackType(card.attackType)),
                      RarityPill(
                          text:
                              '${labelForRarity(card.rarity)} · Lv.${card.level}',
                          color: rarityColor),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Container(
                      width: 90,
                      height: 90,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.3),
                          shape: BoxShape.circle),
                      child: card.artBytes != null
                          ? Image.memory(card.artBytes!, fit: BoxFit.contain)
                          : Icon(card.icon,
                              size: 42, color: colorForElement(card.element)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  StatBar(
                      label: '공격', value: card.attack, color: AppColors.attack),
                  StatBar(
                      label: '체력', value: card.health, color: AppColors.health),
                  StatBar(
                      label: '속도', value: card.speed, color: AppColors.speed),
                  StatBar(
                      label: '특수',
                      value: card.special,
                      color: AppColors.special),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        const Icon(Icons.auto_awesome,
                            size: 16, color: AppColors.gold),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(
                                text: '${card.effectName} · ',
                                style: const TextStyle(
                                    color: AppColors.gold,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12)),
                            TextSpan(
                                text: card.effectDesc,
                                style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontSize: 12)),
                          ])),
                        ),
                      ],
                    ),
                  ),
                  if (card.canonicalKey.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      '모션  walk ${poseReady(card, 'walk') ? '✓' : '⏳'}'
                      '  attack ${poseReady(card, 'attack') ? '✓' : '⏳'}',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.upgrade),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: const Color(0xFF412402),
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              label: const Text('강화하기'),
            ),
          ],
        ),
      ),
    );
  }
}
