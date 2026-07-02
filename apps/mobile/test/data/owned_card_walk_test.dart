import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _card() => const OwnedCard(
      id: 'gen-1', name: 'n', element: CardElement.metal,
      rarity: CardRarity.common, icon: Icons.auto_awesome, level: 1,
      attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: 'k');

void main() {
  test('walkArtBytes 기본 null', () {
    expect(_card().walkArtBytes, isNull);
  });

  test('copyWith(walkArtBytes) 설정 + 나머지 보존', () {
    final w = Uint8List.fromList([1, 2, 3]);
    final c = _card().copyWith(walkArtBytes: w);
    expect(c.walkArtBytes, w);
    expect(c.id, 'gen-1');
    expect(c.canonicalKey, 'k');
    expect(c.attack, 25);
  });

  test('copyWith() 인자 없으면 기존 walk 유지', () {
    final w = Uint8List.fromList([9]);
    final c = _card().copyWith(walkArtBytes: w).copyWith();
    expect(c.walkArtBytes, w);
  });

  test('fromJson walkArtBytes 파라미터 하이드레이트', () {
    final w = Uint8List.fromList([7]);
    final j = _card().toJson();
    final c = OwnedCard.fromJson(j, walkArtBytes: w);
    expect(c.walkArtBytes, w);
  });

  test('fromJson walk 없으면 null (구 JSON 후방호환)', () {
    final c = OwnedCard.fromJson(_card().toJson());
    expect(c.walkArtBytes, isNull);
  });

  test('toJson에 walk 키 없음(파일 존재로 관리)', () {
    expect(_card().toJson().containsKey('walkArtBytes'), isFalse);
  });
}
