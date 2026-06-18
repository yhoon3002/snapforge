/// 전투 시뮬 튜닝 상수 일원화. 모두 시작값(튜닝 대상). 순수 Dart.
class BattleConfig {
  // 시간
  static const int tickRate = 30; // ticks/sec
  static const int matchDurationTicks = 5400; // 180s

  // 에너지
  static const double energyStart = 5.0;
  static const double secondsPerEnergy = 2.7; // CR ≈ 2.8 (튜닝 대상)
  static const double energyRegenPerTick = 1.0 / (secondsPerEnergy * tickRate);
  static const double energyMax = 10.0;

  // 핸드/덱
  static const int handSize = 4;

  // 필드
  static const double fieldW = 360;
  static const double fieldH = 640;
  static const List<double> laneX = [72, 180, 288]; // 좌/중/우
  static const double laneSpacing = 108; // laneX[1]-laneX[0]
  static const double riverY = 320; // fieldH/2
  static const double meSpawnY = 336; // 강 바로 뒤(me 진영)
  static const double aiSpawnY = 304; // 강 바로 뒤(ai 진영)

  // 전투(스탯→값)
  static const double moveBase = 8; // units/sec
  static const double moveK = 0.6;
  static const double atkBaseSeconds = 1.2;
  static const double atkSpeedK = 40;
  static const double unitAttackRange = 22;
  static const double aggroRadius = 80; // < laneSpacing, >= unitAttackRange

  // 타워(스탯 100예산과 별개)
  static const double kingHp = 600;
  static const double kingAttack = 20;
  static const double kingRange = 90;
  static const int kingAttackIntervalTicks = 30;
  static const double laneTowerHp = 360;
  static const double laneTowerAttack = 18;
  static const double laneTowerRange = 80;
  static const int laneTowerAttackIntervalTicks = 33;

  // 도달 판정 epsilon
  static const double reachEpsilon = 1.0;

  // 충돌·분리 (사이클 D — 겹침 방지). 에너지/스탯 페이싱과 무관한 신규 튜닝값.
  static const double unitCollisionRadius = 10;
  static const double towerObstacleRadius = 24;
  static const int separationIterations = 2;
}
