import 'battle_state.dart';
import 'input.dart';

/// 입력 생성자(AI/사람/네트워크 공통). 매 틱 0개 이상의 입력을 낸다.
abstract class Commander {
  List<BattleInput> decide(BattleState state, int tick);
}
