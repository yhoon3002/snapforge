/// 전투 시뮬 튜닝 상수 일원화. 모두 시작값(튜닝 대상). 순수 Dart.
class BattleConfig {
  // 시간
  static const int tickRate = 30; // ticks/sec
  static const int matchDurationTicks = 5400; // 180s

  // 에너지
  static const double energyStart = 5.0;
  static const double secondsPerEnergy = 2.0; // 평균-7 페이싱(was 2.7)
  static const double energyRegenPerTick = 1.0 / (secondsPerEnergy * tickRate);
  static const double energyMax = 14.0; // = 평균 cost 7 × secondsPerEnergy 2.0(평균-7 페이싱, was 10)
  // TODO(balance-명시4): 티어형 전환 후 실사진 실분포 확인 시 재산정 — 지금 변경 금지.

  // 핸드/덱
  static const int handSize = 4;

  // 필드
  static const double fieldW = 360;
  static const double fieldH = 640;
  static const double riverY = 320; // fieldH/2
  static const double meSpawnY = 336; // 강 바로 뒤(me 진영)
  static const double aiSpawnY = 304; // 강 바로 뒤(ai 진영)

  // 전투(스탯→값)
  static const double moveBase = 8; // units/sec
  static const double moveK = 0.6;
  static const double atkBaseSeconds = 1.2;
  static const double atkSpeedK = 40;
  static const double unitAttackRange = 22;
  static const double rangedAttackRange = 55; // 병종(사거리 확장 v1) — ranged 전용.
  // ⚠️ 튜닝 시 rangedAttackRange <= aggroRadius(80) 유지: 넘으면 타깃획득이 사거리보다
  // 짧은 데서 게이트돼 원거리가 풀사거리 교전을 못 한다(acquireTarget이 aggroRadius로 제한).
  static const double aggroRadius = 80; // 교전 시작 거리(>= unitAttackRange; ranged 상한)

  // 밸런스 배수(1차 밸런스 패스 2026-07-15) — 전투 치명도 교정
  // 유닛 maxHp 전역 배수: 유닛vs유닛 1~2방 → 3~6방(HP:공격 비율 상향). 하니스로 역산.
  static const double unitHpScale = 2.2;

  // 타워(스탯 100예산과 별개; 1차 밸런스 패스로 트림 — 유닛→lane 6~10방 타깃)
  static const double kingHp = 400; // was 600 (승리조건 탱커, 유닛→king ~14방)
  static const double kingAttack = 20;
  static const double kingRange = 90;
  static const int kingAttackIntervalTicks = 30;
  static const double laneTowerHp = 200; // was 360 (유닛→lane ~8방)
  static const double laneTowerAttack = 18;
  static const double laneTowerRange = 80;
  static const int laneTowerAttackIntervalTicks = 33;

  // 도달 판정 epsilon
  static const double reachEpsilon = 1.0;

  // 충돌·분리 (사이클 D — 겹침 방지). 에너지/스탯 페이싱과 무관한 신규 튜닝값.
  static const double unitCollisionRadius = 10;
  static const double towerObstacleRadius = 24;
  static const int separationIterations = 2;
  static const double kAnchorSoftRatio = 0.15; // 소프트 앵커: 앵커 흡수 push 비율(0=완전벽,0.5=대칭). S2 drift≤10 가드에 맞춤.
  static const double kSlideStrength = 0.5; // 접선 슬라이드: mover 변위의 접선 성분 가중(0=순수분리,1=최대).

  // 효과(사이클 C). 시작값(핫리로드 튜닝). special(0~100)에 선형 스케일.
  static const double explodeRadius = 45;
  static const double explodeDamageK = 1.2; // AoE = special × K × 상성배수
  static const double auraRadius = 60;
  static const double healPerSecK = 0.6; // healPerTick = special × K / tickRate
  static const int healMaxTargets = 2; // A2: 틱당 힐 대상 상한(최저 hp K명) — ×N 무한 지탱 차단
  static const double shieldRadius = 55;
  static const double shieldK = 2.0; // shield = special × K
}
