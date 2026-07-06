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

/// per-pose retryCount 파서(`'${kind}RetryCount'`). 없으면 0.
int parsePoseRetryCount(Map<String, dynamic> j, String kind) =>
    (j['${kind}RetryCount'] as num?)?.toInt() ?? 0;

/// 실패 UI 임계(백엔드 POSE_MAX_RETRIES 미러). 이 이상 실패 + status=='failed'면 [다시 시도]/[삭제].
const int kPoseFailRetryThreshold = 3;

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

/// 상세 화면 전용: 포즈 상태 조회 + 재시도. no-throw(조회 실패→null / 재시도 실패→무시).
/// PoseClient(requestPose/pollPose)와 분리 — 기존 PoseClient fake를 안 깨기 위함.
abstract class PoseStatusClient {
  /// GET /pose?kind= → (status, retryCount). 네트워크/비200 → null(조회 불가). 절대 throw 안 함.
  Future<({String status, int retryCount})?> fetchPoseStatus(String kind, String key);

  /// POST /pose/{key}/retry?kind=. no-throw.
  Future<void> retryPose(String kind, String key);
}

class HttpWalkPoseClient implements WalkPoseClient, PoseClient, PoseStatusClient {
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

  @override
  Future<({String status, int retryCount})?> fetchPoseStatus(
      String kind, String key) async {
    try {
      final r = await http
          .get(Uri.parse('$kBackendBaseUrl/api/v1/cards/pose/$key?kind=$kind'))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null; // 조회 불가 → null(⏳ 폴백)
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      return (status: parsePoseStatus(j, kind), retryCount: parsePoseRetryCount(j, kind));
    } catch (_) {
      return null; // 오프라인/에러 → null, 절대 실패 UI 아님
    }
  }

  @override
  Future<void> retryPose(String kind, String key) async {
    try {
      await http
          .post(Uri.parse('$kBackendBaseUrl/api/v1/cards/pose/$key/retry?kind=$kind'))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      // no-throw
    }
  }
}
