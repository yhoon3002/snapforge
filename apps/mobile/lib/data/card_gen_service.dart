import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'models/game_models.dart';

/// 백엔드 베이스 URL. 기본=로컬, 실기기/터널은 런타임 주입(하드코딩 금지):
///   flutter run --dart-define=BACKEND_URL=http://192.168.0.5:8000
///   flutter run --dart-define=BACKEND_URL=https://<cloudflared>.trycloudflare.com
const String kBackendBaseUrl = String.fromEnvironment(
  'BACKEND_URL',
  defaultValue: 'http://localhost:8000',
);

const _elementByName = {
  'metal': CardElement.metal,
  'organic': CardElement.organic,
  'liquid': CardElement.liquid,
  'electronic': CardElement.electronic,
  'mineral': CardElement.mineral,
};
const _effectByName = {
  'explode': EffectId.explode,
  'healAura': EffectId.healAura,
  'shield': EffectId.shield,
  'none': EffectId.none,
};
const _rarityByName = {
  'common': CardRarity.common,
  'rare': CardRarity.rare,
  'epic': CardRarity.epic,
  'legendary': CardRarity.legendary,
};
const _attackTypeByName = {
  'melee': AttackType.melee,
  'ranged': AttackType.ranged,
};
const _effectLabel = {
  EffectId.explode: ('폭발', '파괴 시 주변 적에게 폭발 피해'),
  EffectId.healAura: ('회복 오라', '주변 아군 지속 회복'),
  EffectId.shield: ('보호막', '배치 시 주변 아군에 흡수 실드'),
  EffectId.none: ('없음', '특수 효과 없음'),
};

int _asInt(dynamic v) =>
    (v as num?)?.toInt() ?? 25; // int/double/null 허용(seam 방어)

/// 순수: 응답 JSON → OwnedCard. (테스트용으로 분리)
OwnedCard ownedCardFromResponse(Map<String, dynamic> j,
    {required String id, String canonicalKey = ''}) {
  final effect = _effectByName[j['effect']] ?? EffectId.none;
  final label = _effectLabel[effect]!;
  final sprite = j['spriteBase64'];
  return OwnedCard(
    id: id,
    name: j['name'] as String? ?? '수수께끼 물체',
    element: _elementByName[j['element']] ?? CardElement.metal,
    rarity: _rarityByName[j['rarity']] ?? CardRarity.common,
    icon: Icons.auto_awesome, // artBytes 있으면 미사용(폴백용)
    level: 1,
    attack: _asInt(j['attack']),
    health: _asInt(j['health']),
    speed: _asInt(j['speed']),
    special: _asInt(j['special']),
    effectName: label.$1,
    effectDesc: label.$2,
    effect: effect,
    artBytes: sprite is String ? base64Decode(sprite) : null,
    canonicalKey: canonicalKey,
    attackType: _attackTypeByName[j['attackType']] ?? AttackType.melee,
  );
}

/// 순수: generate-art 응답 + 인식결과 → OwnedCard. 인식의 canonicalKey를 카드에 전파
/// (MISS 카드에도 키를 실어야 CollectionStore.ensureWalk가 generate-pose를 호출해 walk 생성;
/// 빈 키면 ensureWalk가 단락돼 walk가 안 생김).
OwnedCard ownedCardFromGenerateArt(Map<String, dynamic> j, RecognitionResult r) =>
    ownedCardFromResponse(j, id: r.card!.id, canonicalKey: r.canonicalKey);

class RecognitionResult {
  final String status; // hit | miss | retake
  final OwnedCard? card; // retake면 null (hit/miss는 non-null)
  final String canonicalKey;
  final Map<String, dynamic> raw; // generate-art 핸드오프용
  final String description; // 인식 영어 묘사(generate-art 라벨 t2i용)
  final String typicalShape; // 인식 물체 형태 묘사(generate-art monster geometry용)
  final String geometryStyle; // typicalShape의 스타일 태그(generate-art 핸드오프용)
  final String visualFeatures; // 카테고리-전형 색/마킹(generate-art monster surface용)
  final String temperament; // 인식 물체 성격 레지스터(generate-art monster tone용)
  final String? message; // retake 안내문
  RecognitionResult(this.status, this.card, this.canonicalKey, this.raw,
      {this.description = '',
      this.typicalShape = '',
      this.geometryStyle = '',
      this.visualFeatures = '',
      this.temperament = 'cool',
      this.message});
}

RecognitionResult parseRecognize(Map<String, dynamic> j) {
  final status = j['status'] as String? ?? 'retake';
  final card = j['card'] as Map<String, dynamic>?;
  final desc = j['description'] as String? ?? '';
  // 카드 없는 응답(retake, 또는 미래 error/nsfw 등)은 전부 retake로 안전 처리 →
  // capture_screen이 r.card!를 만지지 않고 라이브 복귀+안내한다.
  if (status == 'retake' || card == null) {
    return RecognitionResult('retake', null, '', const {},
        message: j['message'] as String? ?? '물체가 안 잡혔어요 — 다시 찍어주세요');
  }
  final id = 'gen-${DateTime.now().microsecondsSinceEpoch}';
  final key = j['canonicalKey'] as String? ?? '';
  final ts = j['typicalShape'] as String? ?? '';
  final gs = j['geometryStyle'] as String? ?? '';
  final vf = j['visualFeatures'] as String? ?? '';
  final tm = j['temperament'] as String? ?? 'cool';
  return RecognitionResult(
    status,
    ownedCardFromResponse(card, id: id, canonicalKey: key),
    key,
    // 빈문자 폴백 유지(null→백엔드 'none' 슬러그 오염 방지) + description/geometry 핸드오프
    {...card,
      'canonicalKey': key,
      'description': desc,
      'typicalShape': ts,
      'geometryStyle': gs,
      'visualFeatures': vf,
      'temperament': tm},
    description: desc,
    typicalShape: ts,
    geometryStyle: gs,
    visualFeatures: vf,
    temperament: tm,
  );
}

Future<RecognitionResult> recognizePhoto(Uint8List bytes) async {
  final req = http.MultipartRequest(
      'POST', Uri.parse('$kBackendBaseUrl/api/v1/cards/recognize'))
    ..files
        .add(http.MultipartFile.fromBytes('photo', bytes, filename: 'p.jpg'));
  final resp = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 30)));
  if (resp.statusCode != 200) throw Exception('인식 실패(${resp.statusCode})');
  return parseRecognize(jsonDecode(resp.body) as Map<String, dynamic>);
}

Future<OwnedCard> generateArt(Uint8List bytes, RecognitionResult r) async {
  final req = http.MultipartRequest(
      'POST', Uri.parse('$kBackendBaseUrl/api/v1/cards/generate-art'))
    ..files.add(http.MultipartFile.fromBytes('photo', bytes, filename: 'p.jpg'))
    ..fields['recognition'] = jsonEncode(r.raw);
  final resp = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 120)));
  if (resp.statusCode != 200) throw Exception('생성 실패(${resp.statusCode})');
  final j = jsonDecode(resp.body) as Map<String, dynamic>;
  // miss 경로에서만 호출 → card non-null. canonicalKey 전파(walk 파이프라인).
  return ownedCardFromGenerateArt(j, r);
}

/// 재생성 실패(statusCode 보존): 409=원본 사진 없음, 502=생성 실패 등. UI가 사유형으로 분기.
class RegenerateException implements Exception {
  final int statusCode;
  RegenerateException(this.statusCode);
}

/// 저장된 원본 사진으로 재-인식 → 코스메틱 세트+스프라이트 갱신(정체성 불변, 포즈 리셋).
/// 카드 상세 [아트 재생성] 버튼이 호출. 409(원본없음)/502(생성실패)는 RegenerateException으로 보존.
Future<Uint8List> regenerateArt(String canonicalKey) async {
  final resp = await http
      .post(Uri.parse('$kBackendBaseUrl/api/v1/cards/canonical/$canonicalKey/regenerate'))
      .timeout(const Duration(seconds: 120));
  if (resp.statusCode != 200) throw RegenerateException(resp.statusCode); // 409=원본없음, 502=생성실패
  final j = jsonDecode(resp.body) as Map<String, dynamic>;
  final s = j['spriteBase64'];
  if (s is! String) throw RegenerateException(resp.statusCode);
  return base64Decode(s);
}
