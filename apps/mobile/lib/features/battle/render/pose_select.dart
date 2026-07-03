/// 2프레임 워크사이클: 이동 중 + walk 존재 시 시간에 따라 idle↔walk 프레임을 교대(다리
/// 교대 효과). true=walk 프레임, false=idle 프레임. 정지·walk 없음·interval<=0 → false.
/// [phaseOffset]으로 유닛별 교대 시점을 어긋내 군무(동시 교대)를 막는다.
/// 순수(ui.Image 무관·시간 주입). sim/결정성과 무관 — 렌더 전용.
bool walkFrameOn({
  required bool moving,
  required bool hasWalk,
  required double elapsed,
  required double interval,
  double phaseOffset = 0,
}) {
  if (!moving || !hasWalk || interval <= 0) return false;
  return ((elapsed / interval) + phaseOffset).floor().isOdd;
}
