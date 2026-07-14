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
  final bool anyDamage;              // 비구조 유닛이 실제 데미지를 입은 적 있나(hp<maxHp) — state-only 가드가 놓친 무데미지 교착 탐지
  final bool frozen;                 // (S3) 뒤 유닛이 마지막 120틱 비트-동일 pos로 영구 동결(finding B) — advance>0만으론 못 잡음
  _Run(this.dump, this.opposingEngaged, this.engageTick,
      {this.anyDamage = false, this.frozen = false});
}

/// me/ai 덱 + 배치(owner,pos,tick) 목록으로 sim 구동. every 30틱 ASCII 덤프.
_Run _run(DeckSpec me, DeckSpec ai,
    List<(bool /*isMe*/, Vec2, int)> deploys, int ticks) {
  final sim = BattleSim(meDeck: me, aiDeck: ai, seed: 7);
  final buf = StringBuffer();
  var engaged = false;
  int? engageTick;
  var anyDamage = false;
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
    // 실제 데미지 교환 탐지: 비구조 유닛이 한 번이라도 hp<maxHp면 교전이 데미지를
    // 냈다는 뜻(attacking-무데미지 교착이면 영원히 false). state-only 가드의 사각 보완.
    if (sim.state.entities.any((e) => !e.isStructure && e.hp < e.maxHp)) {
      anyDamage = true;
    }
    if (t % 30 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
  }
  return _Run(buf.toString(), engaged, engageTick, anyDamage: anyDamage);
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
    expect(r.anyDamage, isTrue,
        reason: '다리 교전이 실제 데미지를 교환해야(attacking-무데미지 아님)');
    expect(run().dump, r.dump); // 결정성
    // (T3 finding A, T4에서 해소) 이전엔 두 유닛이 강 중심선(riverY=320)을 사이에
    // 두고 onBridge로 'attacking' 진입하면 hp가 영구 불변(무데미지 교착)이었다 —
    // targeting.dart(stepToward)는 sameSide||onBridge를 봤으나 battle_sim.dart의
    // 실제 데미지 게이트는 sameSide만 검사해 onBridge 예외가 없었기 때문. T4가
    // 두 게이트를 공유 BattleField.canEngage로 단일화해 다리 유닛이 실제 데미지를
    // 교환하게 했고, 위 anyDamage 가드가 이 회귀를 상시 방지한다. task-4-report.md 참조.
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
    // engageTick 필드를 maxDrift로 재사용: 앵커면 변위 작음.
    // ⚠️ 의도 변경(before/after) — 소프트 앵커(kAnchorSoftRatio=0.2) 도입에 따른 갱신:
    //   BEFORE(완전벽): drift ≤ 10(=unitCollisionRadius) — 앵커 0% 밀림 단언.
    //   AFTER(소프트 앵커): 앵커가 뒤 근접의 지속 압력에 소량(bounded) 밀림.
    //     실측 steady-state drift=11px(>10). CR식 소프트 앵커는 완전벽이 아니라
    //     "조금 밀리되 자리를 대체로 지킴". bound를 uu(=2*unitCollisionRadius=20,
    //     1 유닛 지름)로 갱신 — 여전히 강한 가드: 밀려-이탈(원안 오검출 시 drift 130px)이
    //     아니라 1 유닛 지름 내 소폭 유지임을 단언. (soft-anchor task-1 참조.)
    expect(r.engageTick!, lessThanOrEqualTo(20),
        reason: '정지 사격 원거리 변위(px)가 소폭이어야(소프트 앵커, ≤ uu). drift=${r.engageTick}');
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
    // ⚠️ r0 좌표 수정(T3 finding C): 원안 (72,450)은 아군 다리타워 중심 (72,448)에서
    // 2px라 분리반경(unitCollisionRadius+towerObstacleRadius=34) 안에서 타워 남쪽
    // 축상으로 영구 고정됐다. 타워 북쪽(강 쪽)·중심에서 38px(>24) 떨어진 (72,410)로
    // 이동 — 다리 x=72·me 배치구역 유지, 앞 유닛 m0(72,420) 뒤에서 병목으로 진입.
    const r0Deploy = Vec2(72, 410);
    // r0(id9) per-tick y 추적: A 수정으로 앞 유닛이 죽으면 r0가 전진하는지(finding B),
    // 아니면 여전히 비트-동일 pos로 영구 동결하는지 관측(coarse ASCII로는 못 봄).
    _Run run() {
      final sim = BattleSim(meDeck: me, aiDeck: _deck(AttackType.melee), seed: 7);
      final deploys = <(bool, Vec2, int)>[
        (true, const Vec2(72, 420), 1),
        (true, r0Deploy, 8),
        (false, const Vec2(72, 240), 1),
      ];
      final buf = StringBuffer();
      var engaged = false; var anyDamage = false;
      final r0y = <double>[]; // deploy(tick8) 이후 r0 y
      for (var t = 0; t < 300; t++) {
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
        if (!engaged && meAtk && aiAtk) engaged = true;
        if (sim.state.entities.any((e) => !e.isStructure && e.hp < e.maxHp)) {
          anyDamage = true;
        }
        for (final e in es) {
          if (e.cardId == 'r0') r0y.add(e.pos.y);
        }
        if (t % 30 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
      }
      // engageTick 필드를 r0 순전진(deploy y - 최종 y, px)으로 재사용: 양수면 강 쪽
      // 전진, ~0이면 정체. 마지막 120틱 전부 비트-동일이면 "동결"로 판정.
      final r0Advance = r0y.isEmpty ? 0 : (r0Deploy.y - r0y.last).round();
      final tail = r0y.length >= 120 ? r0y.sublist(r0y.length - 120) : r0y;
      final r0Frozen = tail.isNotEmpty && tail.every((v) => v == tail.first);
      buf.write('r0: samples=${r0y.length} '
          'firstY=${r0y.isEmpty ? "-" : r0y.first} lastY=${r0y.isEmpty ? "-" : r0y.last} '
          'advance=${r0Advance}px frozenTail120=$r0Frozen\n');
      return _Run(buf.toString(), engaged, r0Advance,
          anyDamage: anyDamage, frozen: r0Frozen);
    }
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    // 가드: 최종적으로 교전이 일어남(누군가 교전 도달) + 데미지 실제 교환(A 해소).
    expect(r.opposingEngaged, isTrue, reason: '병목이 영구 정체가 아니어야(누군가 교전 도달)');
    expect(r.anyDamage, isTrue, reason: '병목 교전이 실제 데미지를 교환해야(A 해소)');
    // 뒤 유닛(r0) 정체 없음: A 수정으로 앞 유닛이 죽어 r0가 강 쪽으로 전진해야 한다.
    // engageTick 필드에 r0 순전진(px)을 실었다 — 양수(전진)여야 finding B 해소.
    expect(r.engageTick!, greaterThan(0),
        reason: 'A 수정 후 앞 유닛 사망→뒤 유닛(r0) 전진해야(영구 동결 아님). advance=${r.engageTick}px');
    // ⭐ finding B 판별(advance>0로는 못 잡는 사각): B의 실제 실패모드는 r0가 ~51px
    // 큐 위치로 전진 후 마지막 120틱을 비트-동일 pos로 영구 동결하는 것 — 그래도
    // advance>0은 통과한다. frozenTail120 플래그를 직접 부정해 그 동결을 잡는다.
    expect(r.frozen, isFalse,
        reason: 'r0가 마지막 120틱 영구 동결 아님 = B 해소. advance=${r.engageTick}px');
    expect(run().dump, r.dump); // 결정성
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
    expect(r.anyDamage, isTrue,
        reason: '다리 끝 교전이 실제 데미지를 교환해야(S1과 같은 무데미지 교착 아님)');
    expect(run().dump, r.dump); // 결정성
    // (T3 finding A, T4에서 해소) 이전엔 S1과 동일한 무데미지 교착 — 둘 다
    // 'attacking'으로 얼어붙어 hp=60이 220틱 내내 불변인 영구 스탠드오프였다.
    // canEngage 단일화로 다리 유닛이 실제 데미지를 교환·해소한다(anyDamage 가드).
  });
}
