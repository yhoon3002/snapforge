import 'battle_field.dart';

/// AI/사람/네트워크 공통 전투 입력.
sealed class BattleInput {
  final int tick;
  const BattleInput(this.tick);
}

/// 카드 배치 입력. depthY 미지정 시 기본 스폰 깊이.
class DeployInput extends BattleInput {
  final String cardId;
  final Lane lane;
  final double? depthY;
  const DeployInput({
    required this.cardId,
    required this.lane,
    required int tick,
    this.depthY,
  }) : super(tick);
}
