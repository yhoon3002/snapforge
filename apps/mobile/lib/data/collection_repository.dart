import 'dart:typed_data';

import 'models/game_models.dart';

/// 컬렉션(촬영 카드) 영속 저장소. 지금 Local, 미래 Server 구현으로 교체.
/// mock 카드는 다루지 않는다(코드 시드). 촬영 카드만 영속.
abstract class CollectionRepository {
  /// 저장된 촬영 카드(최신 우선). 손상/없음/버전불일치 → 빈 목록(throw 안 함).
  Future<List<OwnedCard>> loadCaptured();

  /// 촬영 카드 1장 영속(이미지 파일 + 메타 재기록). 동시 호출 안전.
  Future<void> addCaptured(OwnedCard card);

  /// id로 삭제(메타 + 이미지 파일). 미래 삭제 UI용.
  Future<void> removeCaptured(String id);

  /// 카드 1장의 walk 포즈 이미지 저장(<id>.walk.png). idle과 독립·추가.
  Future<void> addWalk(String id, Uint8List walkBytes);
}
