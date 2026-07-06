import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/collection_store.dart';
import '../../data/models/game_models.dart';
import '../../data/walk_pose_service.dart';
import '../../shared/card_widgets.dart';

class CardDetailScreen extends StatefulWidget {
  final OwnedCard card;
  final PoseStatusClient? statusClient; // 테스트 주입(기본 HttpWalkPoseClient)
  const CardDetailScreen({super.key, required this.card, this.statusClient});

  @override
  State<CardDetailScreen> createState() => _CardDetailScreenState();
}

class _CardDetailScreenState extends State<CardDetailScreen> {
  late final PoseStatusClient _client =
      widget.statusClient ?? HttpWalkPoseClient();
  final Map<String, ({String status, int retryCount})?> _fetched = {};

  @override
  void initState() {
    super.initState();
    _refreshPoses();
  }

  Future<void> _refreshPoses() async {
    final c = widget.card;
    if (c.canonicalKey.isEmpty) return;
    for (final kind in const ['walk', 'attack']) {
      if (poseReady(c, kind)) continue; // 로컬에 있으면 조회 불필요
      final r = await _client.fetchPoseStatus(kind, c.canonicalKey);
      if (mounted) setState(() => _fetched[kind] = r);
    }
  }

  bool _isFailed(String kind) {
    final f = _fetched[kind];
    return f != null &&
        f.status == 'failed' &&
        f.retryCount >= kPoseFailRetryThreshold;
  }

  Future<void> _retry(String kind) async {
    await _client.retryPose(kind, widget.card.canonicalKey);
    if (mounted) {
      setState(() => _fetched[kind] = (status: 'none', retryCount: 0));
    }
  }

  void _delete() {
    collectionStore.removeCaptured(widget.card);
    Navigator.of(context).pop();
  }

  String _poseGlyph(String kind) {
    if (poseReady(widget.card, kind)) return '✓';
    return _isFailed(kind) ? '✗' : '⏳';
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final rarityColor = colorForRarity(card.rarity);
    final anyFailed = _isFailed('walk') || _isFailed('attack');
    return Scaffold(
      appBar: AppBar(title: Text(card.name), backgroundColor: AppColors.bg),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Container(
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
                              ? Image.memory(card.artBytes!,
                                  fit: BoxFit.contain)
                              : Icon(card.icon,
                                  size: 42,
                                  color: colorForElement(card.element)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      StatBar(
                          label: '공격',
                          value: card.attack,
                          color: AppColors.attack),
                      StatBar(
                          label: '체력',
                          value: card.health,
                          color: AppColors.health),
                      StatBar(
                          label: '속도',
                          value: card.speed,
                          color: AppColors.speed),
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
                                        color:
                                            Colors.white.withValues(alpha: 0.8),
                                        fontSize: 12)),
                              ])),
                            ),
                          ],
                        ),
                      ),
                      if (card.canonicalKey.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          '모션  walk ${_poseGlyph('walk')}  attack ${_poseGlyph('attack')}',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.6),
                              fontSize: 12),
                        ),
                        if (anyFailed) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (_isFailed('walk'))
                                _FailAction(
                                    label: '다시 시도',
                                    onTap: () => _retry('walk')),
                              if (_isFailed('attack'))
                                _FailAction(
                                    label: '다시 시도',
                                    onTap: () => _retry('attack')),
                              const Spacer(),
                              _FailAction(
                                  label: '카드 삭제', danger: true, onTap: _delete),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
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

class _FailAction extends StatelessWidget {
  final String label;
  final bool danger;
  final VoidCallback onTap;
  const _FailAction(
      {required this.label, required this.onTap, this.danger = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: danger ? AppColors.attack : AppColors.gold,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}
