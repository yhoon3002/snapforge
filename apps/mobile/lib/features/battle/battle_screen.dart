import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/collection_store.dart';
import '../../data/models/game_models.dart';
import 'ai_preset.dart';
import 'battle_controller.dart';
import 'sim/sandbox_config.dart';
import 'render/battle_game.dart';
import 'render/battle_hud.dart';
import 'render/battle_viewport.dart';
import 'sim/battle_field.dart';
import 'sim/battle_state.dart';
import 'unit_adapter.dart';

/// 전투 화면: Flame 게임 + HUD/결과 오버레이 호스트.
class BattleScreen extends StatefulWidget {
  final List<OwnedCard> playerDeck; // DeckStore 활성 덱
  final int seed;
  final SandboxConfig sandbox; // 기본 OFF = 프로덕션 동작
  const BattleScreen({
    super.key,
    required this.playerDeck,
    required this.seed,
    this.sandbox = const SandboxConfig(),
  });

  @override
  State<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends State<BattleScreen> {
  late final BattleController controller;
  late final Map<String, OwnedCard> cardLookup;
  late final BattleGame game;
  String? _selectedCardId;

  @override
  void initState() {
    super.initState();
    cardLookup = {for (final c in collectionStore.cards) c.id: c};
    controller = BattleController(
      playerDeck: toDeckSpec(widget.playerDeck),
      aiDeck: aiPresetDeck(),
      seed: widget.seed,
      sandbox: widget.sandbox,
    );
    game = BattleGame(controller: controller, cardLookup: cardLookup);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _onFieldTapUp(TapUpDetails d) {
    final cardId = _selectedCardId;
    if (cardId == null) return;
    final size = context.size;
    if (size == null) return;
    final vp = BattleViewport(screenSize: size);
    final logical = vp.screenToLogical(d.localPosition);
    if (!BattleField.inDeployZone(Owner.me, logical)) return;
    controller.enqueueDeploy(cardId, logical);
    setState(() => _selectedCardId = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          GestureDetector(
            onTapUp: _onFieldTapUp,
            child: GameWidget(game: game),
          ),
          BattleHud(
            controller: controller,
            cardLookup: cardLookup,
            selectedCardId: _selectedCardId,
            onSelectCard: (id) => setState(() => _selectedCardId = id),
            // 무한엘릭서는 sim 게이트(owner==me)와 HUD 탭 게이트 양쪽을 우회해야 동작.
            infiniteEnergy: widget.sandbox.infiniteEnergy,
          ),
          _ResultOverlay(controller: controller),
          if (widget.sandbox.active)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(left: 8, top: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 진행 중 전투를 중도 이탈하는 첫 경로(무제한이면 결과 오버레이가 안 뜸).
                    IconButton(
                      key: const Key('sandbox-leave'),
                      icon: const Icon(Icons.close),
                      tooltip: '나가기',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Container(
                      key: const Key('sandbox-badge'),
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.deepOrange.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        '샌드박스',
                        style:
                            TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ResultOverlay extends StatelessWidget {
  final BattleController controller;
  const _ResultOverlay({required this.controller});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final r = controller.result;
        if (r == null) return const SizedBox.shrink();
        final label = switch (r.winner) {
          BattleWinner.me => '승리!',
          BattleWinner.ai => '패배',
          BattleWinner.draw => '무승부',
        };
        return Container(
          color: Colors.black.withValues(alpha: 0.6),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 32, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('홈으로'),
              ),
            ],
          ),
        );
      },
    );
  }
}
