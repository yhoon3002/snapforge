import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/game_models.dart';
import '../../data/mock/mock_data.dart';
import '../../data/deck_store.dart';
import '../../shared/card_widgets.dart';
import '../battle/battle_screen.dart';
import '../battle/sim/sandbox_config.dart';
import '../deck/deck_builder_screen.dart';
import '../deck/deck_logic.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const player = mockPlayer;
    // 디버그 전용 로컬 상태(전체 rebuild 시 off로 리셋 = 안전). StatefulBuilder가 관리.
    bool sandboxOn = false;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _HudRow(player: player),
              const SizedBox(height: 12),
              const _RankBanner(player: player),
              const Spacer(),
              ListenableBuilder(
                listenable: deckStore,
                builder: (context, _) =>
                    _DeckPreview(cards: deckStore.activeDeck),
              ),
              const Spacer(),
              StatefulBuilder(
                builder: (context, setLocal) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 디버그: 밸런스 샌드박스(무한 엘릭서·튼튼 타워·무제한 시간). 명시 라벨 = 실수 방지.
                    SwitchListTile(
                      key: const Key('sandbox-toggle'),
                      value: sandboxOn,
                      onChanged: (v) => setLocal(() => sandboxOn = v),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('샌드박스 (밸런스 테스트)',
                          style: TextStyle(fontSize: 13)),
                    ),
                    FilledButton.icon(
                      onPressed: () {
                        final r = battleDeckFrom(deckStore.activeDeck);
                        final messenger = ScaffoldMessenger.of(context);
                        if (!r.playable) {
                          messenger.showSnackBar(const SnackBar(
                            content: Text(
                                '준비 중 카드가 많아 전투를 시작할 수 없어요 (최소 $kMinBattleDeckSize장 필요)'),
                            duration: Duration(seconds: 3),
                          ));
                          return;
                        }
                        if (r.excludedCount > 0) {
                          messenger.showSnackBar(SnackBar(
                            content: Text('준비 중 카드 ${r.excludedCount}장을 빼고 시작해요'),
                            duration: const Duration(seconds: 2),
                          ));
                        }
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => BattleScreen(
                              playerDeck: r.kept, // 완성 카드만 — deckStore는 불변
                              seed: DateTime.now().millisecondsSinceEpoch &
                                  0x7fffffff,
                              sandbox: sandboxOn
                                  ? const SandboxConfig(
                                      infiniteEnergy: true,
                                      towerHpMultiplier: 10,
                                      unlimitedTime: true)
                                  : const SandboxConfig(),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.bolt),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.gold,
                        foregroundColor: const Color(0xFF412402),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        textStyle: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                      label: const Text('전투 시작'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Row(
                children: [
                  Expanded(
                      child: _MiniTile(icon: Icons.checklist, label: '일일 퀘스트')),
                  SizedBox(width: 8),
                  Expanded(
                      child:
                          _MiniTile(icon: Icons.local_activity, label: '배틀패스')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HudRow extends StatelessWidget {
  final PlayerProfile player;
  const _HudRow({required this.player});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Stat(
            icon: Icons.emoji_events,
            color: AppColors.trophy,
            value: '${player.trophies}'),
        const SizedBox(width: 12),
        _Stat(
            icon: Icons.diamond,
            color: AppColors.speed,
            value: '${player.crystals}'),
        const Spacer(),
        IconButton(onPressed: () {}, icon: const Icon(Icons.settings_outlined)),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  const _Stat({required this.icon, required this.color, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 4),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _RankBanner extends StatelessWidget {
  final PlayerProfile player;
  const _RankBanner({required this.player});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(player.rankTier,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('다음 티어 ${(player.rankProgress * 100).round()}%',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 12)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: player.rankProgress,
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.1),
              valueColor: const AlwaysStoppedAnimation(AppColors.gold),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeckPreview extends StatelessWidget {
  final List<OwnedCard> cards;
  const _DeckPreview({required this.cards});

  @override
  Widget build(BuildContext context) {
    final used = deckBudget(cards);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const DeckBuilderScreen()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text('내 덱',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 13)),
                  const SizedBox(width: 6),
                  Icon(Icons.edit,
                      size: 14, color: Colors.white.withValues(alpha: 0.5)),
                ],
              ),
              Text('예산 $used/$kDeckBudgetMax',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 13)),
            ],
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [for (final c in cards) _CardThumb(card: c)],
          ),
        ],
      ),
    );
  }
}

class _CardThumb extends StatelessWidget {
  final OwnedCard card;
  const _CardThumb({required this.card});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Center(
              child: card.artBytes != null
                  ? Padding(
                      padding: const EdgeInsets.all(4),
                      child:
                          Image.memory(card.artBytes!, fit: BoxFit.contain))
                  : Icon(card.icon, color: colorForElement(card.element))),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: CostBadge(cost: card.deckCost, size: 16),
        ),
      ],
    );
  }
}

class _MiniTile extends StatelessWidget {
  final IconData icon;
  final String label;
  const _MiniTile({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.white.withValues(alpha: 0.8)),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
