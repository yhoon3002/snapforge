import 'vec2.dart';

/// AI/사람/네트워크 공통 전투 입력.
sealed class BattleInput {
  final int tick;
  const BattleInput(this.tick);
}

/// 카드 배치 입력. pos = 논리 좌표(자유 배치). 검증/클램프는 BattleSim.
class DeployInput extends BattleInput {
  final String cardId;
  final Vec2 pos;
  const DeployInput({
    required this.cardId,
    required this.pos,
    required int tick,
  }) : super(tick);
}
