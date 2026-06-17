import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/game_models.dart';
import '../../data/mock/mock_data.dart';
import 'ai_preset.dart';
import 'battle_controller.dart';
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
  const BattleScreen({super.key, required this.playerDeck, required this.seed});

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
    cardLookup = {for (final c in mockCollection) c.id: c};
    controller = BattleController(
      playerDeck: toDeckSpec(widget.playerDeck),
      aiDeck: aiPresetDeck(),
      seed: widget.seed,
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
    final lane = _laneForX(logical.x);
    controller.enqueueDeploy(cardId, lane, logical.y);
    setState(() => _selectedCardId = null);
  }

  Lane _laneForX(double x) {
    var best = Lane.left;
    var bestD = double.infinity;
    for (final lane in Lane.values) {
      final dd = (BattleField.laneCenterX(lane) - x).abs();
      if (dd < bestD) {
        bestD = dd;
        best = lane;
      }
    }
    return best;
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
          ),
          _ResultOverlay(controller: controller),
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
