import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/collection_store.dart';
import '../../data/deck_store.dart';
import '../../data/models/game_models.dart';
import '../../shared/card_widgets.dart';
import 'deck_logic.dart';

class DeckBuilderScreen extends StatefulWidget {
  const DeckBuilderScreen({super.key});

  @override
  State<DeckBuilderScreen> createState() => _DeckBuilderScreenState();
}

class _DeckBuilderScreenState extends State<DeckBuilderScreen> {
  late List<OwnedCard> _draft;

  @override
  void initState() {
    super.initState();
    _draft = List.of(deckStore.activeDeck);
    collectionStore.addListener(_onCollectionChanged); // 캡처 카드 추가 시 갱신
  }

  @override
  void dispose() {
    collectionStore.removeListener(_onCollectionChanged);
    super.dispose();
  }

  void _onCollectionChanged() {
    if (mounted) setState(() {});
  }

  // 카드 id로 식별(안정 고유 키).
  bool _inDraft(OwnedCard c) => _draft.any((d) => d.id == c.id);

  void _toggle(OwnedCard c) {
    if (_inDraft(c)) {
      setState(() => _draft.removeWhere((d) => d.id == c.id));
      return;
    }
    if (pickerBlockReason(c, _draft, selected: false) != null) return; // 방어(호출측이 이미 게이트)
    setState(() => _draft.add(c));
  }

  void _save() {
    deckStore.save(_draft);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final used = deckBudget(_draft);
    final reason = deckSaveBlockReason(_draft);
    final overBudget = used > kDeckBudgetMax;
    final collection = collectionStore.cards; // mock 시드 + 캡처 카드

    return Scaffold(
      appBar: AppBar(title: const Text('덱 편집'), backgroundColor: AppColors.bg),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HeaderBar(slots: _draft.length, budget: used, overBudget: overBudget),
          _SelectedSlots(draft: _draft, onRemove: _toggle),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              '보유 카드 ${collection.length}',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.72,
              ),
              itemCount: collection.length,
              itemBuilder: (context, i) {
                final card = collection[i];
                final selected = _inDraft(card);
                final reason = pickerBlockReason(card, _draft, selected: selected);
                final disabled = !selected && reason != null;
                return _PickerCard(
                  card: card,
                  selected: selected,
                  disabled: disabled,
                  onTap: () {
                    if (disabled) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(reason), duration: const Duration(seconds: 2)),
                      );
                      return;
                    }
                    _toggle(card);
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: _SaveBar(
        reason: reason,
        onSave: reason == null ? _save : null,
      ),
    );
  }
}

class _HeaderBar extends StatelessWidget {
  final int slots;
  final int budget;
  final bool overBudget;
  const _HeaderBar(
      {required this.slots, required this.budget, required this.overBudget});

  @override
  Widget build(BuildContext context) {
    final budgetColor = overBudget ? AppColors.attack : Colors.white;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('슬롯 $slots/$kMaxDeckSize',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          Row(
            children: [
              const Icon(Icons.diamond, size: 16, color: AppColors.speed),
              const SizedBox(width: 4),
              Text('예산 $budget/$kDeckBudgetMax',
                  style: TextStyle(
                      color: budgetColor, fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }
}

class _SelectedSlots extends StatelessWidget {
  final List<OwnedCard> draft;
  final void Function(OwnedCard) onRemove;
  const _SelectedSlots({required this.draft, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (var i = 0; i < kMaxDeckSize; i++)
            if (i < draft.length)
              _FilledSlot(card: draft[i], onTap: () => onRemove(draft[i]))
            else
              const _EmptySlot(),
        ],
      ),
    );
  }
}

class _FilledSlot extends StatelessWidget {
  final OwnedCard card;
  final VoidCallback onTap;
  const _FilledSlot({required this.card, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: colorForElement(card.element).withValues(alpha: 0.6)),
            ),
            child: Center(
                child: card.artBytes != null
                    ? Padding(
                        padding: const EdgeInsets.all(4),
                        child: Image.memory(card.artBytes!,
                            fit: BoxFit.contain))
                    : Icon(card.icon, color: colorForElement(card.element))),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: CostBadge(cost: card.deckCost, size: 18),
          ),
          Positioned(
            top: 2,
            left: 2,
            child: AttackTypeBadge(
              icon: iconForAttackType(card.attackType),
              color: colorForAttackType(card.attackType),
              size: 16,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot();

  @override
  Widget build(BuildContext context) {
    return DottedSlot(
      child: Icon(Icons.add,
          color: Colors.white.withValues(alpha: 0.25), size: 20),
    );
  }
}

class _PickerCard extends StatelessWidget {
  final OwnedCard card;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;
  const _PickerCard({
    required this.card,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rarityColor = colorForRarity(card.rarity);
    final borderColor = selected
        ? AppColors.gold
        : rarityColor.withValues(alpha: 0.6);
    return Opacity(
      opacity: disabled ? 0.4 : 1.0,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: borderColor, width: selected ? 2 : 1.5),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Center(
                          child: card.artBytes != null
                              ? Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Image.memory(card.artBytes!,
                                      fit: BoxFit.contain))
                              : Icon(card.icon,
                                  size: 40,
                                  color: colorForElement(card.element)),
                        ),
                        Positioned(
                          bottom: 4,
                          left: 4,
                          child: AttackTypeBadge(
                            icon: iconForAttackType(card.attackType),
                            color: colorForAttackType(card.attackType),
                            size: 18,
                          ),
                        ),
                      ],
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
                  const SizedBox(height: 8),
                ],
              ),
            ),
            Positioned(
              top: 6,
              left: 6,
              child: CostBadge(cost: card.deckCost),
            ),
            if (selected)
              const Positioned(
                top: 6,
                right: 6,
                child: Icon(Icons.check_circle, color: AppColors.gold, size: 20),
              ),
            if (motionPending(card))
              const Positioned(
                bottom: 4,
                right: 4,
                child: MotionPendingBadge(size: 18),
              ),
          ],
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  final String? reason;
  final VoidCallback? onSave;
  const _SaveBar({required this.reason, required this.onSave});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (reason != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(reason!,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 12)),
              ),
            FilledButton(
              onPressed: onSave,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: const Color(0xFF412402),
                disabledBackgroundColor:
                    AppColors.gold.withValues(alpha: 0.25),
                padding: const EdgeInsets.symmetric(vertical: 16),
                minimumSize: const Size.fromHeight(52),
                textStyle: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600),
              ),
              child: const Text('덱 저장'),
            ),
          ],
        ),
      ),
    );
  }
}
