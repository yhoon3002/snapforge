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
  test('attackArtBytes 기본 null', () {
    expect(_card().attackArtBytes, isNull);
  });

  test('copyWith(attackArtBytes) 설정 + 나머지 보존', () {
    final a = Uint8List.fromList([1, 2, 3]);
    final c = _card().copyWith(attackArtBytes: a);
    expect(c.attackArtBytes, a);
    expect(c.id, 'gen-1');
    expect(c.canonicalKey, 'k');
    expect(c.attack, 25);
  });

  test('copyWith() 인자 없으면 기존 attack 유지', () {
    final a = Uint8List.fromList([9]);
    final c = _card().copyWith(attackArtBytes: a).copyWith();
    expect(c.attackArtBytes, a);
  });

  test('copyWith(walkArtBytes)는 attack을 건드리지 않음(독립 필드)', () {
    final w = Uint8List.fromList([4]);
    final a = Uint8List.fromList([5]);
    final c = _card().copyWith(attackArtBytes: a).copyWith(walkArtBytes: w);
    expect(c.walkArtBytes, w);
    expect(c.attackArtBytes, a); // 보존
  });

  test('fromJson attackArtBytes 파라미터 하이드레이트', () {
    final a = Uint8List.fromList([7]);
    final j = _card().toJson();
    final c = OwnedCard.fromJson(j, attackArtBytes: a);
    expect(c.attackArtBytes, a);
  });

  test('fromJson attack 없으면 null (구 JSON 후방호환)', () {
    final c = OwnedCard.fromJson(_card().toJson());
    expect(c.attackArtBytes, isNull);
  });

  test('toJson에 attack 키 없음(파일 존재로 관리)', () {
    expect(_card().toJson().containsKey('attackArtBytes'), isFalse);
  });
}
