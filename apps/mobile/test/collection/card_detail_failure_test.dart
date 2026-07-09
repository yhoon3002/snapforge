import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/card_gen_service.dart' show RegenerateException;
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/data/walk_pose_service.dart';
import 'package:snapforge/features/collection/card_detail_screen.dart';

class _FakeStatus implements PoseStatusClient {
  final ({String status, int retryCount})? result;
  _FakeStatus(this.result);
  @override
  Future<({String status, int retryCount})?> fetchPoseStatus(String kind, String key) async => result;
  @override
  Future<void> retryPose(String kind, String key) async {}
}

// 항상 null(조회 불가) 폴백 — 재생성 테스트는 포즈 상태 무관, 실패 UI 노이즈만 제거.
final _noStatus = _FakeStatus(null);

OwnedCard _card({String canonicalKey = 'k'}) => OwnedCard(
  id: 'x', name: '테스트', element: CardElement.metal, rarity: CardRarity.common,
  icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
  effectName: 'e', effectDesc: 'd', canonicalKey: canonicalKey); // 포즈 없음 → 조회 대상

Future<void> _pump(WidgetTester t, PoseStatusClient c) async {
  await t.pumpWidget(MaterialApp(home: CardDetailScreen(card: _card(), statusClient: c)));
  await t.pumpAndSettle();
}

Future<void> _pumpRegen(WidgetTester t, RegenerateArtFn regen,
    {String canonicalKey = 'k'}) async {
  await t.pumpWidget(MaterialApp(
      home: CardDetailScreen(
          card: _card(canonicalKey: canonicalKey),
          statusClient: _noStatus,
          regenerateArt: regen)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('failed && retry>=3 → 재시도/삭제 버튼', (t) async {
    await _pump(t, _FakeStatus((status: 'failed', retryCount: 3)));
    expect(find.text('다시 시도'), findsWidgets);
    expect(find.text('카드 삭제'), findsWidgets);
  });
  testWidgets('pending → ⏳, 버튼 없음', (t) async {
    await _pump(t, _FakeStatus((status: 'pending', retryCount: 0)));
    expect(find.text('다시 시도'), findsNothing);
  });
  testWidgets('조회 실패(null) → ⏳ 폴백, 실패 UI 없음', (t) async {
    await _pump(t, _FakeStatus(null));
    expect(find.text('다시 시도'), findsNothing);
    expect(find.text('카드 삭제'), findsNothing);
  });

  group('아트 재생성', () {
    testWidgets('canonicalKey 있으면 버튼 노출', (t) async {
      await _pumpRegen(t, (_) async => Uint8List.fromList([1]));
      expect(find.text('아트 재생성'), findsOneWidget);
    });

    testWidgets('canonicalKey 비면 버튼 미노출', (t) async {
      await _pumpRegen(t, (_) async => Uint8List.fromList([1]), canonicalKey: '');
      expect(find.text('아트 재생성'), findsNothing);
    });

    testWidgets('취소 누르면 재생성 호출 안 함, 스낵바 없음', (t) async {
      var called = false;
      await _pumpRegen(t, (_) async {
        called = true;
        return Uint8List.fromList([1]);
      });
      await t.tap(find.text('아트 재생성'));
      await t.pumpAndSettle();
      expect(find.text('아트 재생성'), findsWidgets); // 다이얼로그 열림(버튼 라벨과 겹칠 수 있어 findsWidgets)
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(called, isFalse);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('성공 → "재생성 완료" 스낵바', (t) async {
      await _pumpRegen(t, (key) async {
        expect(key, 'k');
        return Uint8List.fromList([1, 2, 3]);
      });
      await t.tap(find.text('아트 재생성'));
      await t.pumpAndSettle();
      await t.tap(find.text('재생성')); // 다이얼로그 확인 버튼
      await t.pumpAndSettle();
      expect(find.text('재생성 완료'), findsOneWidget);
    });

    testWidgets('409 → "원본 사진이 없어 재생성 불가" 사유형 스낵바', (t) async {
      await _pumpRegen(t, (_) async => throw RegenerateException(409));
      await t.tap(find.text('아트 재생성'));
      await t.pumpAndSettle();
      await t.tap(find.text('재생성'));
      await t.pumpAndSettle();
      expect(find.text('원본 사진이 없어 재생성 불가'), findsOneWidget);
    });

    testWidgets('502(그 외) → "재생성 실패 — 원본 유지" 스낵바', (t) async {
      await _pumpRegen(t, (_) async => throw RegenerateException(502));
      await t.tap(find.text('아트 재생성'));
      await t.pumpAndSettle();
      await t.tap(find.text('재생성'));
      await t.pumpAndSettle();
      expect(find.text('재생성 실패 — 원본 유지'), findsOneWidget);
    });

    testWidgets('처리 중엔 버튼 비활성 + 로딩 라벨', (t) async {
      final completer = Completer<Uint8List>();
      await _pumpRegen(t, (_) => completer.future);
      await t.tap(find.text('아트 재생성'));
      await t.pumpAndSettle();
      await t.tap(find.text('재생성'));
      await t.pump(); // 다이얼로그 닫힘 + setState(_regenerating=true) 반영, await 전
      expect(find.text('재생성 중…'), findsOneWidget);
      // OutlinedButton.icon은 내부적으로 OutlinedButton의 private 서브클래스를 반환하므로
      // byType(OutlinedButton)(정확한 runtimeType 매칭)로는 못 찾음 — predicate로 `is` 매칭.
      final disabledFinder =
          find.byWidgetPredicate((w) => w is OutlinedButton && w.onPressed == null);
      expect(disabledFinder, findsOneWidget); // 비활성
      completer.complete(Uint8List.fromList([9]));
      await t.pumpAndSettle();
      expect(find.text('재생성 완료'), findsOneWidget);
    });
  });

  group('regenerateFailureMessage(순수)', () {
    test('409 → 원본없음 사유형', () {
      expect(regenerateFailureMessage(409), '원본 사진이 없어 재생성 불가');
    });
    test('502 등 그 외 → 일반 실패', () {
      expect(regenerateFailureMessage(502), '재생성 실패 — 원본 유지');
      expect(regenerateFailureMessage(500), '재생성 실패 — 원본 유지');
    });
  });
}
