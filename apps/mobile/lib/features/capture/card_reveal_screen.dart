import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/collection_store.dart';
import '../../data/models/game_models.dart';
import 'dart:io';

class CardRevealScreen extends StatelessWidget {
  final RevealedCard card;
  final String? imagePath;

  /// 생성 카드(있으면 아트=artBytes·"수집"이 collectionStore.add). null=미리보기.
  final OwnedCard? generated;
  const CardRevealScreen(
      {super.key, required this.card, this.imagePath, this.generated});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Spacer(),
              _RevealCard(card: card, imagePath: imagePath, generated: generated),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    if (generated != null) collectionStore.add(generated!);
                    Navigator.of(context).pop();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.gold,
                    foregroundColor: const Color(0xFF412402),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    textStyle: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  child: Text(generated != null ? '수집' : '컬렉션에 추가'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RevealCard extends StatelessWidget {
  final RevealedCard card;
  final String? imagePath;
  final OwnedCard? generated;
  const _RevealCard({required this.card, this.imagePath, this.generated});

  @override
  Widget build(BuildContext context) {
    final rarityColor = colorForRarity(card.rarity);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: rarityColor.withValues(alpha: 0.7), width: 2),
        boxShadow: [
          BoxShadow(
              color: rarityColor.withValues(alpha: 0.25),
              blurRadius: 24,
              spreadRadius: 2),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _Pill(
                  text: labelForElement(card.element),
                  color: colorForElement(card.element)),
              _Pill(text: labelForRarity(card.rarity), color: rarityColor),
            ],
          ),
          const SizedBox(height: 16),
          Center(
            child: ClipOval(
              child: SizedBox(
                width: 96,
                height: 96,
                child: generated?.artBytes != null
                    ? Image.memory(generated!.artBytes!, fit: BoxFit.cover)
                    : (imagePath != null
                        ? Image.file(File(imagePath!), fit: BoxFit.cover)
                        : Container(
                            color: Colors.black.withValues(alpha: 0.3),
                            child: Icon(Icons.inventory_2_outlined,
                                size: 44, color: colorForElement(card.element)),
                          )),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
              child: Text(card.name,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700))),
          const SizedBox(height: 16),
          _StatBar(label: '공격', value: card.attack, color: AppColors.attack),
          _StatBar(label: '체력', value: card.health, color: AppColors.health),
          _StatBar(label: '속도', value: card.speed, color: AppColors.speed),
          _StatBar(label: '특수', value: card.special, color: AppColors.special),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome, size: 16, color: AppColors.gold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: '${card.effectName} · ',
                        style: const TextStyle(
                            color: AppColors.gold,
                            fontWeight: FontWeight.w700,
                            fontSize: 12),
                      ),
                      TextSpan(
                        text: card.effectDesc,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 12),
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatBar extends StatelessWidget {
  final String label;
  final int value;
  final Color color;
  const _StatBar(
      {required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
              width: 32,
              child: Text(label, style: const TextStyle(fontSize: 12))),
          const SizedBox(width: 8),
          Expanded(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value / 50.0), // 50 기준 비율 바
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) => ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: t.clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  valueColor: AlwaysStoppedAnimation(color),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 24,
            child: Text('$value',
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color color;
  const _Pill({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}
