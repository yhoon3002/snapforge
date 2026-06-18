# 촬영물 → 2.5D 캐릭터 카드 파이프라인 (thin-slice) 설계 문서

- 날짜: 2026-06-18
- 대상: `apps/backend`(얇은 생성 엔드포인트) + `apps/mobile`(촬영·컬렉션·리빌·전투 렌더)
- 상태: 승인됨 (writing-plans 단계, 빌드 순서 ①→②)
- 별개 워크스트림(배틀 사이클과 독립). 상위 컨셉: `docs/architecture.md`.

## 1. 목표 & 범위

"찍은 게 캐릭터가 돼 싸운다"를 **end-to-end** 증명: 촬영 → AI가 스탯/원소/효과 결정 → 물체가 **2.5D 캐릭터로 생성** → 컬렉션 카드 → **기존 2.5D 전투**에 등장.

**넣는 것:** 변환(촬영→Claude 멀티모달→카드 JSON, **합100 정규화**)·캐릭터화(fal.ai img2img + 배경제거)·조립(컬렉션 추가, 기존 Cycle B 어댑터·Cycle C 효과에 먹임)·렌더(전투 빌보드가 생성 스프라이트)·얇은 FastAPI 엔드포인트·블로킹 "제작 중…" UX.
**안 넣는 것(전부 나중):** dedup(CLIP/pgvector)·캐싱 DB·커스텀 LoRA·결정적 룰북·재시작 영속성. **매 사진 = 새 카드.**

핵심 결정(승인): **스프라이트=base64 인라인 / 요청=블로킹 long-POST / 생성 카드=컬렉션만(기존 덱 빌더로 편입).**

## 2. 아키텍처 (end-to-end)
```
촬영(XFile bytes) ─http POST(multipart)→ /api/v1/cards/generate-from-photo
  [백엔드 무상태]  Claude 멀티모달(드래프트 카드 JSON)
                 → 정규화(합100·축 클램프·원소5·효과풀·rarity=효과티어)  ← §3
                 → 스프라이트(①=업로드 사진 다운스케일 echo / ②=fal img2img + fal rembg)  ← §6
                 → {카드 필드 + spriteBase64}  (단일 블로킹 응답)
  [앱] OwnedCard(artBytes=decode(base64)) → 리빌(실데이터+아트) → "수집" → collectionStore.add
     → 기존 덱 빌더로 덱 편입 → 전투 빌보드가 artBytes 이미지(E/F 경로 그대로)  ← §5
```
백엔드 **DB 없음**(무상태). **sim·결정성·purity 무관** — 생성된 *카드 데이터*만 `UnitSpec` 고정 입력으로 들어감(콘텐츠 생성에 결정성 강제 안 함).

## 3. 백엔드 — 생성 엔드포인트 (`apps/backend`, 얇게)

- 라우터 `app/routers/cards.py` — **`POST /api/v1/cards/generate-from-photo`**, `multipart/form-data` 필드 `photo`(이미지). `api.py`에 `include_router(cards_router, prefix="/cards", tags=["cards"])`.
- 스키마 `app/schemas/card.py` — `GeneratedCardResponse`:
  ```
  { name: str, element: "metal|organic|liquid|electronic|mineral",
    attack: int, health: int, speed: int, special: int,   # 합=100 보장
    effect: "explode|healAura|shield|none",
    rarity: "common|rare|epic",                            # = 효과 티어 → 앱 deckCost 파생
    spriteBase64: str }                                    # PNG base64(데이터 URI 아님, raw)
  ```
- 서비스 `app/services/card_pipeline.py` — Claude→정규화→gen→bg 오케스트레이션. **①: gen/bg는 stub**(입력 사진을 512px 다운스케일해 PNG base64 echo). **②: 실제 fal 호출로 swap**(앱·응답 형태 불변).
- 통합 `app/integrations/claude_card.py`(anthropic SDK 멀티모달 → 드래프트 dict), `app/integrations/fal_gen.py`·`fal_bg.py`(②).
- **§3 정규화(결정적 순수 함수 `normalize_card`):**
  - **예산 불변(LLM 합 불신):** 4축 raw→음수 0(전부 0이면 [25,25,25,25])→비례 합100 float→정수 반올림→잔차를 최대축에 보정해 **합 정확히 100**.
  - **축 클램프(합 보존 이동):** `<minAxis(10)`인 축은 10으로 올리고 부족분을 최대축에서 차감, `>maxAxis(70)`인 축은 70으로 내리고 잉여를 최소축에 가산 → 합 100 유지, 각 축 [10,70].
  - **원소:** 문자열→5종, 불일치/누락 시 `metal` 기본.
  - **효과:** {explode,healAura,shield,none}만 허용. **프롬프트로 제약 + 풀 밖이면 서버에서 `none`으로 default**(reject 아닌 안전 강등).
  - **rarity=효과 티어:** none→common·shield/healAura→rare·explode→epic (앱이 `deckCostForRarity`로 deckCost 1/2/3 파생).
  - 정규화 실패 불가(전부 방어적 기본값) → 앱은 항상 유효 카드 수신.
- 설정 `core/config.py`: `claude_api_key: str=""`·`fal_key: str=""`(.env, **미커밋**, `.env.example`에 키 이름만). requirements 추가: `anthropic`·`httpx`·`pillow`(②: `fal-client`).
- 에러: Claude/fal 호출 실패 → **502 + 메시지**. 앱은 로딩 화면에서 에러+재시도.

## 4. 모바일 — 클라이언트·스토어·모델

- `pubspec.yaml`에 **`http`** 추가.
- `data/card_gen_service.dart` — **리포지토리 seam**(후에 OpenAPI 클라이언트로 교체). 사진 bytes → `http.MultipartRequest` POST(타임아웃 넉넉, 예 90s) → `GeneratedCardResponse` 파싱 → `OwnedCard` 빌드(artBytes=`base64Decode(spriteBase64)`, element/effect 문자열→enum, rarity→deckCost 파생, id=앱 생성 유니크, icon=기본 폴백, level=1, effectName/Desc=EffectId 라벨맵).
- `data/collection_store.dart` — **`CollectionStore extends ChangeNotifier`**: `List<OwnedCard>` (mockCollection 시드) + `add(OwnedCard)`(앞/뒤 삽입 후 notify). 전역 `collectionStore`. **collection 화면·전투 `cardLookup`이 여기서 읽음**(기존 `const mockCollection` 직접 읽기 대체). deckStore 패턴과 동형.
- `data/models/game_models.dart` `OwnedCard` += **`final Uint8List? artBytes`**(기본 null → `icon` 폴백 = 기존 mock 무회귀). 생성자 optional.

## 5. 전투 렌더 — 이미지 빌보드 (E/F 경로 *재사용*, [필수])

- **`_drawIcon` 호출부만 교체**: `_drawEntities`의 빌보드 그리기에서 `cardId`→art 캐시 조회. **있으면 이미지, 없으면 기존 아이콘 폴백.** 위치(`bill`)·depth 스케일(`r`=scaleAt 파생)·idle bob·그림자·hit flash·death fade·투사체/strike/스파크 VFX는 **전부 그대로**(새 렌더 경로 만들지 않음).
  ```
  art = _artCache[card.id];
  art != null ? _drawArtImage(canvas, art, bill, r) : _drawIcon(canvas, icon, bill, r, ...);
  ```
- **사망 fade 고스트**도 동일: `_Ghost`가 cardId 보유 → `_artCache` 있으면 페이드 이미지, 없으면 아이콘. (flash/fade 알파 그대로.)
- **[필수] 디코드 1회 + cardId 캐시(F 교훈 — 프레임당 작업 금지):**
  - `final Map<String, ui.Image> _artCache = {}`.
  - **`onLoad`(Flame 라이프사이클, 1회)** 에서 `cardLookup`의 artBytes 보유 카드를 **비동기 디코드**(`dart:ui` `decodeImageFromList`/`instantiateImageCodec`) → `_artCache[card.id]=image`. 디코드 완료 전 프레임은 아이콘 폴백.
  - **draw 루프는 캐시 read만**(동기). 프레임당 디코드·base64 변환 **절대 금지**.
- 컬렉션/리빌 화면(Flutter 위젯)은 `Image.memory(artBytes)`(Flutter 내부 캐시) — Flame 수동 캐시는 전투 렌더 전용.

## 6. 캐릭터화 (②, gen swap-in)

- **img2img: `fal-ai/flux/dev/image-to-image`**(속도 우선 시 `fal-ai/fast-sdxl` img2img). 사진=init image, strength **중간(물체 알아보되 캐릭터화)**.
- 프롬프트: *"2.5D stylized mobile-game character, the photographed object turned into a cute battle creature/mascot, full body, centered, clean studio lighting, vibrant, game asset, plain background"*.
- **배경 제거: fal `imageutils/rembg`**(같은 fal 키, 로컬 onnx 의존 회피) → 투명 PNG. (대안: 로컬 `rembg`.)
- 모델·프롬프트·strength·배경제거 = 백엔드 상수(교체 쉬움). ①→② 전환은 `card_pipeline`의 stub 함수 2개(gen/bg)를 실제 fal 호출로 교체 — 앱·응답·라우터 불변.

## 7. 영속성 / 에러 / 테스트

- **영속성: 인메모리 `collectionStore`**(재시작 소실, v1 OK). artBytes는 메모리 보유.
- 에러: 블로킹 응답 실패(502/타임아웃) → 앱 로딩 화면 에러 메시지 + 재시도. 정규화 방어적이라 카드 데이터는 항상 유효.
- 테스트:
  - 백엔드: **`normalize_card` 순수 단위테스트**(합=100 정확·축 [10,70] 클램프·효과 풀 밖→none·rarity 매핑·전부0→25균등). 엔드포인트는 Claude/fal **mock**(httpx/monkeypatch)로 통합 테스트; 실 호출은 수동.
  - 모바일: `OwnedCard.artBytes` 아이콘 폴백·`collectionStore.add`·`card_gen_service` 응답 파싱(픽스처 JSON→OwnedCard) 단위. **이미지 빌보드·디코드 캐시 = 수동(`flutter run`)**. **기존 테스트 무회귀**(mock 카드 artBytes=null→아이콘).
  - sim/결정성/순수성 **무영향**(생성 카드=또 하나의 고정 `UnitSpec` 입력; 효과는 Cycle C 결정적).

## 8. 분해 & 빌드 순서

**Phase ① — 데이터 흐름(사진=아트, gen 없음):**
- **P1 백엔드 엔드포인트 + 정규화(순수 TDD) + Claude 통합 + gen/bg stub(사진 echo)**. `.env.example` 키.
- **P2 모바일 http 클라이언트 + `OwnedCard.artBytes` + `collectionStore` + 촬영→백엔드→리빌(실카드)→"수집"**.
- **P3 이미지 빌보드 렌더(`onLoad` 디코드 캐시 + `_drawArtImage`) + `cardLookup`=collectionStore + 리빌 아트**. **수동: 촬영→실카드→덱 편입→전투에 사진 등장(end-to-end ①).**

**Phase ② — gen swap-in:**
- **P4 백엔드 fal.ai img2img + fal rembg(stub 교체)**. **수동: 촬영→캐릭터 스프라이트가 리빌·컬렉션·전투에.**
- **P5 검증 + 수동 + 문서(CLAUDE.md·.env.example).** 키는 사용자가 .env 주입.

## 9. 변경/유지 파일

| 구분 | 파일 |
| --- | --- |
| 백엔드(신규) | `routers/cards.py`·`schemas/card.py`·`services/card_pipeline.py`·`integrations/claude_card.py`·(②)`integrations/fal_gen.py`·`fal_bg.py`; 수정 `api.py`·`core/config.py`·`requirements.txt`·`.env.example` |
| 모바일(신규) | `data/card_gen_service.dart`·`data/collection_store.dart`; 수정 `data/models/game_models.dart`(artBytes)·`features/capture/capture_screen.dart`·`card_reveal_screen.dart`·`features/collection/collection_screen.dart`·`features/battle/render/battle_game.dart`(이미지 빌보드+디코드 캐시)·`features/battle/battle_screen.dart`(cardLookup=store)·`pubspec.yaml` |
| 유지 | sim 전체·Cycle B 어댑터(`unit_adapter`)·Cycle C 효과·덱 빌더·HUD·viewport |

## 10. 범위 밖
dedup(CLIP/pgvector)·캐싱 DB·커스텀 LoRA·결정적 룰북·재시작 영속성·인증. 매 사진=새 카드.
