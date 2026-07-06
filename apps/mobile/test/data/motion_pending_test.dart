import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _card({
  String canonicalKey = 'k',
  Uint8List? walkArtBytes,
  Uint8List? attackArtBytes,
}) =>
    OwnedCard(
      id: 'gen-1', name: 'n', element: CardElement.metal,
      rarity: CardRarity.common, icon: Icons.auto_awesome, level: 1,
      attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: canonicalKey,
      walkArtBytes: walkArtBytes, attackArtBytes: attackArtBytes,
    );

void main() {
  final someBytes = Uint8List.fromList([1, 2, 3]);

  test('canonical 있고 walk 있음·attack null → motionPending true', () {
    final c = _card(walkArtBytes: someBytes, attackArtBytes: null);
    expect(motionPending(c), isTrue);
  });

  test('canonical 있고 walk null·attack 있음 → motionPending true', () {
    final c = _card(walkArtBytes: null, attackArtBytes: someBytes);
    expect(motionPending(c), isTrue);
  });

  test('canonical 있고 walk·attack 둘 다 있음 → motionPending false', () {
    final c = _card(walkArtBytes: someBytes, attackArtBytes: someBytes);
    expect(motionPending(c), isFalse);
  });

  test('canonical 있고 둘 다 null → motionPending true', () {
    final c = _card(walkArtBytes: null, attackArtBytes: null);
    expect(motionPending(c), isTrue);
  });

  test('canonicalKey 빈 문자열(mock/구카드)·둘 다 null → motionPending false', () {
    final c = _card(canonicalKey: '', walkArtBytes: null, attackArtBytes: null);
    expect(motionPending(c), isFalse);
  });

  test('poseReady(c, walk) = walkArtBytes != null', () {
    expect(poseReady(_card(walkArtBytes: someBytes), 'walk'), isTrue);
    expect(poseReady(_card(walkArtBytes: null), 'walk'), isFalse);
  });

  test('poseReady(c, attack) = attackArtBytes != null', () {
    expect(poseReady(_card(attackArtBytes: someBytes), 'attack'), isTrue);
    expect(poseReady(_card(attackArtBytes: null), 'attack'), isFalse);
  });
}
