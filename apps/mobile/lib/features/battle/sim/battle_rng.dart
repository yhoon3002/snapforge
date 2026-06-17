/// 시드 기반 결정적 RNG(32-bit LCG, Numerical Recipes 계수).
/// VM·web 모두 동일 결과(32-bit 마스킹). wall-clock/실난수 금지 — 시뮬 결정성 보장.
class BattleRng {
  int _state;
  BattleRng(int seed) : _state = seed & 0xFFFFFFFF;

  int _next() {
    _state = (1664525 * _state + 1013904223) & 0xFFFFFFFF;
    return _state;
  }

  /// [0, maxExclusive) 정수. maxExclusive > 0.
  int nextInt(int maxExclusive) => _next() % maxExclusive;

  /// [0, 1) 실수.
  double nextDouble() => _next() / 0x100000000;
}
