import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/collection_store.dart';
import '../../data/models/game_models.dart';
import '../../shared/card_widgets.dart';
import 'card_detail_screen.dart';

class CollectionScreen extends StatelessWidget {
  const CollectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('컬렉션'), backgroundColor: AppColors.bg),
      body: AnimatedBuilder(
        animation: collectionStore,
        builder: (context, _) {
          final cards = collectionStore.cards;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('보유 카드 ${cards.length}',
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 13)),
                const SizedBox(height: 12),
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.72,
                    ),
                    itemCount: cards.length,
                    itemBuilder: (context, i) => _CollectionCard(card: cards[i]),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CollectionCard extends StatelessWidget {
  final OwnedCard card;
  const _CollectionCard({required this.card});

  @override
  Widget build(BuildContext context) {
    final rarityColor = colorForRarity(card.rarity);
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => CardDetailScreen(card: card)),
      ),
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: rarityColor.withValues(alpha: 0.6), width: 1.5),
            ),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: card.artBytes != null
                        ? Padding(
                            padding: const EdgeInsets.all(8),
                            child: Image.memory(card.artBytes!,
                                fit: BoxFit.contain))
                        : Icon(card.icon,
                            size: 40, color: colorForElement(card.element)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(card.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 4),
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                      color: rarityColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(8)),
                  child: Text('Lv.${card.level}',
                      style: TextStyle(
                          color: rarityColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          Positioned(
            top: 6,
            left: 6,
            child: AttackTypeBadge(
              icon: iconForAttackType(card.attackType),
              color: colorForAttackType(card.attackType),
            ),
          ),
          if (motionPending(card))
            const Positioned(
              bottom: 6,
              right: 6,
              child: MotionPendingBadge(),
            ),
        ],
      ),
    );
  }
}
