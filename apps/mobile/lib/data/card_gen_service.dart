import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'models/game_models.dart';

/// 백엔드 베이스 URL. 기본=로컬, 런타임 지정:
///   flutter run --dart-define=BACKEND_URL=http://192.168.0.5:8000
///   (실기기=맥 LAN IP, 또는 cloudflared 터널 URL 등 일회성 값은 여기로)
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
const _effectLabel = {
  EffectId.explode: ('폭발', '파괴 시 주변 적에게 폭발 피해'),
  EffectId.healAura: ('회복 오라', '주변 아군 지속 회복'),
  EffectId.shield: ('보호막', '배치 시 주변 아군에 흡수 실드'),
  EffectId.none: ('없음', '특수 효과 없음'),
};

int _asInt(dynamic v) => (v as num?)?.toInt() ?? 25; // int/double/null 허용(seam 방어)

/// 순수: 응답 JSON → OwnedCard. (테스트용으로 분리)
OwnedCard ownedCardFromResponse(Map<String, dynamic> j, {required String id}) {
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
  );
}

/// 사진 bytes → 백엔드 → OwnedCard. 블로킹(긴 타임아웃).
Future<OwnedCard> generateCardFromPhoto(Uint8List photoBytes,
    {String filename = 'photo.jpg'}) async {
  final uri = Uri.parse('$kBackendBaseUrl/api/v1/cards/generate-from-photo');
  final req = http.MultipartRequest('POST', uri)
    ..files.add(
        http.MultipartFile.fromBytes('photo', photoBytes, filename: filename));
  final streamed = await req.send().timeout(const Duration(seconds: 90));
  final resp = await http.Response.fromStream(streamed);
  if (resp.statusCode != 200) {
    throw Exception('카드 생성 실패(${resp.statusCode}): ${resp.body}');
  }
  final j = jsonDecode(resp.body) as Map<String, dynamic>;
  final id = 'gen-${DateTime.now().microsecondsSinceEpoch}';
  return ownedCardFromResponse(j, id: id);
}
