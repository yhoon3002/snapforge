import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'card_gen_service.dart' show kBackendBaseUrl;

/// 순수: 응답 → kind별 포즈 상태/스프라이트 (테스트 대상, 네트워크 무관).
/// 필드명은 백엔드 wire per-pose 컨벤션(`'${kind}Status'`/`'${kind}SpriteBase64'`,
/// 예: walk→walkStatus/walkSpriteBase64, attack→attackStatus/attackSpriteBase64).
String parsePoseStatus(Map<String, dynamic> j, String kind) =>
    j['${kind}Status'] as String? ?? 'none';

Uint8List? parsePoseSprite(Map<String, dynamic> j, String kind) {
  final s = j['${kind}SpriteBase64'];
  return s is String ? base64Decode(s) : null;
}

/// walk 전용 파서(하위호환, 필드명 무변경) — parsePose*(j, 'walk')에 위임.
String parseWalkStatus(Map<String, dynamic> j) => parsePoseStatus(j, 'walk');

Uint8List? parseWalkSprite(Map<String, dynamic> j) => parsePoseSprite(j, 'walk');

/// walk 포즈 생성 요청/폴링. 테스트는 fake 주입.
abstract class WalkPoseClient {
  Future<String> requestWalk(String canonicalKey); // POST generate-pose → status
  Future<Uint8List?> pollWalk(String canonicalKey); // GET pose → ready면 bytes
}

/// 일반화된 kind별(walk|attack…) 포즈 클라이언트. attack 등 신규 kind는 이 인터페이스로
/// 주입/fake(WalkPoseClient는 walk 전용 시그니처라 그대로 유지 — 기존 walk 테스트 pin).
abstract class PoseClient {
  Future<String> requestPose(String kind, String key); // POST generate-pose → status
  Future<Uint8List?> pollPose(String kind, String key); // GET pose → ready면 bytes
}

class HttpWalkPoseClient implements WalkPoseClient, PoseClient {
  /// 일반화된 포즈 요청(kind=walk|attack…). POST body `{canonicalKey, kind}`
  /// (백엔드 `GeneratePoseInput.kind`, 기본 "walk").
  @override
  Future<String> requestPose(String kind, String canonicalKey) async {
    try {
      final r = await http
          .post(Uri.parse('$kBackendBaseUrl/api/v1/cards/generate-pose'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'canonicalKey': canonicalKey, 'kind': kind}))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return 'none';
      return parsePoseStatus(jsonDecode(r.body) as Map<String, dynamic>, kind);
    } catch (_) {
      return 'none'; // no-throw: 촬영/전투 안 막음
    }
  }

  /// 일반화된 포즈 폴링(kind=walk|attack…). GET `?kind=`(백엔드 `get_pose` 기본 "walk").
  @override
  Future<Uint8List?> pollPose(String kind, String canonicalKey) async {
    try {
      final r = await http
          .get(Uri.parse(
              '$kBackendBaseUrl/api/v1/cards/pose/$canonicalKey?kind=$kind'))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      return parsePoseSprite(jsonDecode(r.body) as Map<String, dynamic>, kind);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> requestWalk(String canonicalKey) =>
      requestPose('walk', canonicalKey);

  @override
  Future<Uint8List?> pollWalk(String canonicalKey) =>
      pollPose('walk', canonicalKey);
}
