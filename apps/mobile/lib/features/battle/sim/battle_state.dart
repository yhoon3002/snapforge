import '../../../data/models/attack_type.dart';
import '../../../data/models/card_element.dart';
import '../../../data/models/effect_id.dart';
import 'battle_config.dart';
import 'battle_field.dart';
import 'vec2.dart';

enum BattlePhase { playing, ended }

enum BattleWinner { me, ai, draw }

enum BattleEndReason { kingDestroyed, crownsOnTimeout, draw }

class BattleResult {
  final BattleWinner winner;
  final BattleEndReason reason;
  final int endTick;
  const BattleResult(this.winner, this.reason, this.endTick);
}

/// 렌더/AI가 읽는 불변 엔티티 스냅샷.
class EntitySnapshot {
  final int id;
  final String cardId;
  final Owner owner;
  final Vec2 pos;
  final double hp;
  final double maxHp;
  final String state;
  final CardElement element;
  final bool isStructure;
  final bool isKing;
  final Vec2 facing;
  final int? targetId; // VFX: 현재 타깃(읽기전용, sim이 이미 계산)
  final int attackCooldownTicks; // VFX: 발사 검출(쿨다운 점프=발사)
  final double shieldHp; // 효과: 흡수 실드(렌더 버블)
  final EffectId effect; // 효과: 종류(렌더 explode 버스트·aura 글로우)
  final AttackType attackType; // 병종(사거리 확장 v1, 읽기전용)
  const EntitySnapshot({
    required this.id,
    required this.cardId,
    required this.owner,
    required this.pos,
    required this.hp,
    required this.maxHp,
    required this.state,
    required this.element,
    required this.isStructure,
    required this.isKing,
    required this.facing,
    this.targetId,
    this.attackCooldownTicks = 0,
    this.shieldHp = 0,
    this.effect = EffectId.none,
    this.attackType = AttackType.melee,
  });
}

/// 매 틱 불변 스냅샷. 시뮬↔렌더 계약.
class BattleState {
  final int tick;
  final BattlePhase phase;
  final BattleResult? result;
  final List<EntitySnapshot> entities;
  final double meEnergy;
  final double aiEnergy;
  final List<String> meHand;
  final List<String> aiHand;
  final int meCrowns;
  final int aiCrowns;
  final int timeRemainingTicks;
  const BattleState({
    required this.tick,
    required this.phase,
    required this.result,
    required this.entities,
    required this.meEnergy,
    required this.aiEnergy,
    required this.meHand,
    required this.aiHand,
    required this.meCrowns,
    required this.aiCrowns,
    required this.timeRemainingTicks,
  });

  /// UI 없이 전개 검증용 텍스트 덤프(필드를 18×16 그리드로 다운스케일).
  /// 타워: 킹=K/k, 레인타워=T/t. 유닛: me=대문자 'O', ai=소문자 'o'.
  String debugAsciiField({int cols = 18, int rows = 16}) {
    final grid =
        List.generate(rows, (_) => List<String>.filled(cols, '.'));
    int cx(double x) =>
        (x / BattleConfig.fieldW * cols).clamp(0, cols - 1).floor();
    int cy(double y) =>
        (y / BattleConfig.fieldH * rows).clamp(0, rows - 1).floor();
    for (final e in entities) {
      final gx = cx(e.pos.x);
      final gy = cy(e.pos.y);
      final String ch;
      if (e.isStructure) {
        ch = e.isKing
            ? (e.owner == Owner.ai ? 'K' : 'k')
            : (e.owner == Owner.ai ? 'T' : 't');
      } else {
        ch = e.owner == Owner.me ? 'O' : 'o';
      }
      grid[gy][gx] = ch;
    }
    final buf = StringBuffer()
      ..writeln(
          'tick $tick  E me=${meEnergy.toStringAsFixed(1)} ai=${aiEnergy.toStringAsFixed(1)}  crown me=$meCrowns ai=$aiCrowns');
    for (final row in grid) {
      buf.writeln(row.join());
    }
    return buf.toString();
  }
}
