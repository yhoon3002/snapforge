/// 이동 상태 → 그릴 포즈 선택(순수). walk는 이동중 + 존재할 때만, 아니면 idle.
/// 렌더 전용(ui.Image 무관·제네릭). sim/결정성과 무관.
T? poseFor<T>({required bool moving, T? idle, T? walk}) =>
    (moving && walk != null) ? walk : idle;
