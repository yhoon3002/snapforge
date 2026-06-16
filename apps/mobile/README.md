# Snapforge — Mobile (Flutter)

플랫폼 코드(android/ios)를 생성하려면 이 폴더에서:

    flutter create .        # 기존 lib/ 는 유지됨
    flutter pub get
    flutter run

## lib/ 구조
- `core/`     설정·테마·라우터·네트워크·DI
- `data/`     API(생성)·DTO·리포지토리
- `domain/`   엔티티·유스케이스 (선택)
- `features/` 화면 단위 (auth, home, capture, collection, deck, battle, shop, progression, profile)
- `shared/`   공용 위젯·유틸

## 백엔드 연동
백엔드 OpenAPI(`/openapi.json`)에서 Dart 모델·API 클라이언트를 생성해 `lib/data/api`에 둔다.
