import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/attack_type.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(AttackType t) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(cardId: '${t.name}$i', element: CardElement.metal,
            attack: 40, health: 60, speed: 30, special: 10, cost: 1,
            attackType: t)
    ]);

/// 시나리오 실행 결과(육안+가드).
class _Run {
  final String dump;                 // ASCII 스냅샷 누적
  final bool opposingEngaged;        // 양 진영 비구조 유닛이 서로 attacking(교전)한 적 있나
  final int? engageTick;             // 최초 교전 틱
  _Run(this.dump, this.opposingEngaged, this.engageTick);
}

/// me/ai 덱 + 배치(owner,pos,tick) 목록으로 sim 구동. every 30틱 ASCII 덤프.
_Run _run(DeckSpec me, DeckSpec ai,
    List<(bool /*isMe*/, Vec2, int)> deploys, int ticks) {
  final sim = BattleSim(meDeck: me, aiDeck: ai, seed: 7);
  final buf = StringBuffer();
  var engaged = false;
  int? engageTick;
  for (var t = 0; t < ticks; t++) {
    for (final (isMe, pos, dt) in deploys) {
      if (dt == t) {
        final hand = isMe ? sim.state.meHand : sim.state.aiHand;
        if (hand.isNotEmpty) {
          final inp = DeployInput(cardId: hand.first, pos: pos, tick: t);
          isMe ? sim.applyInput(inp) : sim.deployAi(inp);
        }
      }
    }
    sim.tick();
    final es = sim.state.entities.where((e) => !e.isStructure).toList();
    final meAtk = es.any((e) => e.owner.name == 'me' && e.state == 'attacking');
    final aiAtk = es.any((e) => e.owner.name == 'ai' && e.state == 'attacking');
    if (!engaged && meAtk && aiAtk) { engaged = true; engageTick = t; }
    if (t % 30 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
  }
  return _Run(buf.toString(), engaged, engageTick);
}

void main() {
  test('S1 다리 교착 해소: 같은 다리 역방향 크로스 → 교전 발생(영구 moving 아님)', () {
    // me·ai를 다리 x=72 라인 양쪽에 배치 → 서로 향해 크로스 → 다리에서 조우.
    _Run run() => _run(_deck(AttackType.melee), _deck(AttackType.melee),
        [(true, const Vec2(72, 400), 1), (false, const Vec2(72, 240), 1)], 220);
    final r = run();
    // 육안(유저): 대형 덤프
    // ignore: avoid_print
    print(r.dump);
    expect(r.opposingEngaged, isTrue,
        reason: '다리에서 양측 교전이 일어나야(교착 아님). engageTick=${r.engageTick}');
    expect(run().dump, r.dump); // 결정성
    // FINDING(별도 hp-trace로 확인, 이 가드는 못 잡음): 두 유닛이 정확히 강
    // 중심선(riverY=320)을 사이에 두고 onBridge로 'attacking' 진입하면 hp가
    // 영구히 불변(무데미지 교착) — targeting.dart의 canEngage(stepToward)는
    // sameSide||onBridge지만 battle_sim.dart:~154의 실제 데미지 단계는
    // sameSide만 검사해 onBridge 예외가 없다. T1이 "얼어붙어 걷기만" 증상은
    // 고쳤지만 실제 전투 해소는 여전히 막혀있는 별개의 회귀. task-3-report.md
    // 참조.
  });

  test('S2 원거리 밀림 고정: 정지 사격 원거리 pos가 전진 근접에 밀리지 않음', () {
    // ⚠️ 트리거 조정(브리프 원안 → 실측 재설계, 가드 불변식은 그대로):
    // 원안(원거리 1기 vs ai 근접 1기, 400틱)은 실행해보면 ai가 60hp/공격40으로
    // 2타에 죽어(교전 시작 ~t138, 사망 ~t159) 원거리가 새 타깃(적 타워)을 찾아
    // 정당하게 재행군 — "첫 attacking 위치" 고정 앵커와 충돌해 400틱 창에서
    // 그 정당한 행군이 "밀림(drift)"으로 오검출돼 FAIL(drift=130)했다. 브리프
    // 주석 자체가 "근접 여럿(뒤에서 밀착)"을 명시했으나 코드엔 없었으므로, 그
    // 의도대로 me 근접 3기를 원거리 바로 뒤 좁은 다리 통로(x=72)에 일렬로 배치
    // — ai는 배치하지 않고 원거리가 적 타워를 직접 저격(강을 완전히 건너
    // sameSide 충족 → 지속 교전, 재행군 불필요)하게 해 측정창을 안전하게 만들고,
    // 동시에 뒤따르는 근접이 좁은 통로에서 지속적으로 부딪히게(충돌 임계
    // unitCollisionRadius*2=20 이내) 해 실제 밀림 압력을 가한다.
    const meMixed = DeckSpec([
      UnitSpec(cardId: 'r0', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1, attackType: AttackType.ranged),
      UnitSpec(cardId: 'm1', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1),
      UnitSpec(cardId: 'm2', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1),
      UnitSpec(cardId: 'm3', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1),
    ]);
    _Run run() {
      final sim = BattleSim(meDeck: meMixed, aiDeck: _deck(AttackType.melee), seed: 7);
      sim.applyInput(const DeployInput(cardId: 'r0', pos: Vec2(72, 400), tick: 0));
      sim.applyInput(const DeployInput(cardId: 'm1', pos: Vec2(72, 420), tick: 0));
      sim.applyInput(const DeployInput(cardId: 'm2', pos: Vec2(72, 440), tick: 0));
      sim.applyInput(const DeployInput(cardId: 'm3', pos: Vec2(72, 460), tick: 0));
      // ai 배치 없음 — r0의 acquireTarget이 적 타워로 즉시 폴백(사망→재행군 없음).
      final buf = StringBuffer();
      // ⭐ 측정 시작점 = r0가 attacking으로 바뀐 "첫 틱의 위치"(고정 앵커).
      // 사거리까지 걸어가는 정상 이동은 제외 — 앵커 후 밀림만 변위로 잡는다.
      Vec2? anchor; var maxDrift = 0.0; var anyAtk = false;
      for (var t = 0; t < 250; t++) {
        sim.tick();
        for (final e in sim.state.entities) {
          if (e.isStructure || e.cardId != 'r0' || e.state != 'attacking') continue;
          anyAtk = true;
          anchor ??= e.pos; // 첫 attacking pos 고정
          final d = (e.pos - anchor).length;
          if (d > maxDrift) maxDrift = d;
        }
        if (t % 60 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
      }
      return _Run(buf.toString(), anyAtk, maxDrift.round());
    }
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    expect(r.opposingEngaged, isTrue, reason: '원거리가 정지 사격 상태에 진입해야 검증 가능');
    // engageTick 필드를 maxDrift로 재사용: 앵커면 변위 작음(≤ unitCollisionRadius).
    expect(r.engageTick!, lessThanOrEqualTo(10),
        reason: '정지 사격 원거리 변위(px)가 작아야(앵커). drift=${r.engageTick}');
    expect(run().engageTick, r.engageTick); // 결정성
  });

  test('S3 혼성 chokepoint: 근접+원거리 전진 시 뒤 유닛 정체 없음(영구 stall 아님)', () {
    // 혼성 덱, me 다수 배치(근접 앞·원거리 뒤). 다리 병목 통과 관찰.
    // ⚠️ 트리거 조정: 브리프 원안은 카드 2장(m0,r0)뿐이라 BattleSim 생성자 assert
    // (덱은 최소 handSize=4장 필요)에 즉시 실패한다. m0·r0 두 장을 핸드 앞순서
    // 그대로 보존한 채(hand.first가 각각 tick1·tick8 배치에 그대로 매칭) 미사용
    // 카드 2장(m1,m2)만 덧붙여 덱 크기를 4로 채운다 — 가드/트리거 의도 불변.
    const me = DeckSpec([
      UnitSpec(cardId: 'm0', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1),
      UnitSpec(cardId: 'r0', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1, attackType: AttackType.ranged),
      UnitSpec(cardId: 'm1', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1),
      UnitSpec(cardId: 'm2', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1),
    ]);
    _Run run() => _run(me, _deck(AttackType.melee), [
          (true, const Vec2(72, 420), 1),
          (true, const Vec2(72, 450), 8),
          (false, const Vec2(72, 240), 1),
        ], 300);
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    // 가드: 최종적으로 교전이 일어남(모든 유닛이 다리 앞에서 영구 정체하지 않음).
    expect(r.opposingEngaged, isTrue, reason: '병목이 영구 정체가 아니어야(누군가 교전 도달)');
    expect(run().dump, r.dump); // 결정성
    // FINDING(가드는 못 잡음 — m0/ai가 attacking에 들어가면 opposingEngaged=true라
    // 통과하지만, 이 가드가 검증하려던 "뒤 유닛(r0) 정체 없음"은 실제로는
    // 위반된다): r0(원거리, tick8 배치)는 3000틱(=100초, 매치 전체보다 김)까지
    // id-trace로 추적해도 (72.0,358.6)에서 비트단위로 영구 동결 — m0가 다리에서
    // 먼저 앵커(attacking, 위 hp 동결 버그로 죽지도 않음)하면 r0는 그 뒤에서
    // unitCollisionRadius*2(=20) 경계까지만 접근 가능하고 그 이상 못 감(유닛-유닛
    // 분리가 항상 y축 전용이라 옆으로 돌아갈 방법이 없음). "일부는 교전 도달"
    // 가드는 통과해도 뒤따르는 유닛의 진짜 "정체 없음"은 실패 — 실제 설계 갭.
    // (부가 관찰: r0를 브리프 원좌표 x=72로 그대로 두면 자기 진영 다리타워
    // 중심(72,448)에서 겨우 2px 떨어진 곳에 배치돼 즉시·영구 장애물 고정(deploy
    // tick부터 300틱 내내 좌표 불변)까지 발생 — 별개의 더 심한 축상 타워충돌
    // 버그. task-3-report.md 참조.)
  });

  test('S4 다리 끝 삼각교착: 다리 위 유닛이 band 밖 적에게 걸어가 교전(제2 교착 없음)', () {
    // me를 다리 위, ai를 다리 끝 바로 밖(band 밖, 반대편)에 근접 배치.
    _Run run() => _run(_deck(AttackType.melee), _deck(AttackType.melee), [
          (true, const Vec2(72, 340), 1),   // 다리 위(band 안, x=72), 강 남
          (false, const Vec2(72, 290), 1),  // 다리 끝 밖(|290-320|=30>24=band 밖), 강 북
        ], 220);
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    expect(r.opposingEngaged, isTrue,
        reason: '다리 끝에서 A가 band 벗어나 B편으로 걸어가 교전해야(제2 교착 없음)');
    expect(run().dump, r.dump); // 결정성
    // FINDING: S1과 동일한 무데미지 교착(위 참조) — hp-trace로 별도 확인함.
    // 둘 다 'attacking'으로 얼어붙어(제2 삼각교착처럼 보이는 walking-deadlock은
    // 없음) 이 가드는 통과하지만, hp=60 그대로 200틱 내내 불변 — 실제로는
    // 전투가 해소되지 않는 영구 스탠드오프.
  });
}
