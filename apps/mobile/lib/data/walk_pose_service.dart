import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'card_gen_service.dart' show kBackendBaseUrl;

/// 순수: 응답 → walk 상태/스프라이트 (테스트 대상, 네트워크 무관).
String parseWalkStatus(Map<String, dynamic> j) =>
    j['walkStatus'] as String? ?? 'none';

Uint8List? parseWalkSprite(Map<String, dynamic> j) {
  final s = j['walkSpriteBase64'];
  return s is String ? base64Decode(s) : null;
}

/// walk 포즈 생성 요청/폴링. 테스트는 fake 주입.
abstract class WalkPoseClient {
  Future<String> requestWalk(String canonicalKey); // POST generate-pose → status
  Future<Uint8List?> pollWalk(String canonicalKey); // GET pose → ready면 bytes
}

class HttpWalkPoseClient implements WalkPoseClient {
  @override
  Future<String> requestWalk(String canonicalKey) async {
    try {
      final r = await http
          .post(Uri.parse('$kBackendBaseUrl/api/v1/cards/generate-pose'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'canonicalKey': canonicalKey}))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return 'none';
      return parseWalkStatus(jsonDecode(r.body) as Map<String, dynamic>);
    } catch (_) {
      return 'none'; // no-throw: 촬영/전투 안 막음
    }
  }

  @override
  Future<Uint8List?> pollWalk(String canonicalKey) async {
    try {
      final r = await http
          .get(Uri.parse('$kBackendBaseUrl/api/v1/cards/pose/$canonicalKey'))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      return parseWalkSprite(jsonDecode(r.body) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}
