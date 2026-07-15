/// 밸런스 샌드박스 오버라이드(불변, 기본 전부 OFF = 프로덕션 동작).
/// battle_sim이 조건부로 소비 — 기본값에서 sim 동작 완전 무변경(골든 by construction).
class SandboxConfig {
  final bool infiniteEnergy; // 예산 게이트 우회(코스트 차감/표시 유지, 바닥서 안 막힘)
  final double towerHpMultiplier; // 타워 maxHp 배수(기본 1.0)
  final bool unlimitedTime; // 타임아웃 종료 스킵(킹 파괴는 여전히 종료)
  const SandboxConfig({
    this.infiniteEnergy = false,
    this.towerHpMultiplier = 1.0,
    this.unlimitedTime = false,
  });

  /// 오버라이드 하나라도 켜졌나(배지·나가기 노출 신호).
  bool get active => infiniteEnergy || towerHpMultiplier != 1.0 || unlimitedTime;
}
