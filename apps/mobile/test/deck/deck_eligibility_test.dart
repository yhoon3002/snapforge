import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/deck/deck_logic.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'dart:typed_data';

final _px = Uint8List.fromList([1]);

OwnedCard _c(String id,
    {String canonicalKey = '', Uint8List? walk, Uint8List? attack, int special = 25}) {
  return OwnedCard(
    id: id, name: id, element: CardElement.metal, rarity: CardRarity.common,
    icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: special,
    effectName: '', effectDesc: '',
    canonicalKey: canonicalKey, walkArtBytes: walk, attackArtBytes: attack,
  );
}

void main() {
  group('equipReady', () {
    test('mock(canonicalKey 빈)은 포즈 없어도 편성 가능', () {
      expect(equipReady(_c('m')), isTrue);
    });
    test('canonical + walk·attack 둘 다 있으면 편성 가능', () {
      expect(equipReady(_c('r', canonicalKey: 'k', walk: _px, attack: _px)), isTrue);
    });
    test('canonical인데 attack 없으면 편성 불가', () {
      expect(equipReady(_c('r', canonicalKey: 'k', walk: _px)), isFalse);
    });
    test('canonical인데 walk 없으면 편성 불가', () {
      expect(equipReady(_c('r', canonicalKey: 'k', attack: _px)), isFalse);
    });
  });

  group('pickerBlockReason', () {
    test('이미 담긴 카드(selected)는 항상 null(제거 가능)', () {
      final c = _c('r', canonicalKey: 'k'); // 미완성이어도
      expect(pickerBlockReason(c, [c], selected: true), isNull);
    });
    test('미완성 카드는 모션 사유', () {
      final c = _c('r', canonicalKey: 'k', walk: _px); // attack 없음
      expect(pickerBlockReason(c, const [], selected: false), contains('모션'));
    });
    test('덱 가득(8장)이면 슬롯 사유', () {
      final full = [for (var i = 0; i < 8; i++) _c('f$i')];
      final c = _c('m'); // 완성(mock)
      expect(pickerBlockReason(c, full, selected: false), contains('가득'));
    });
    test('예산 초과면 예산 사유', () {
      // special 높음 → deckCost 큼(costFromStats 클램프 9 도달에 special>=145 필요; 90은 cost=7로 불충분 —
      // 6장*7+7=49<=58이라 예산초과 안 됨. 200으로 cost=9 보장해 6*9+9=63>58 재현).
      final draft = [for (var i = 0; i < 6; i++) _c('b$i', special: 200)];
      final c = _c('m', special: 200);
      expect(pickerBlockReason(c, draft, selected: false), contains('예산'));
    });
    test('완성 카드 + 여유 → null', () {
      expect(pickerBlockReason(_c('m'), const [], selected: false), isNull);
    });
  });

  group('battleDeckFrom', () {
    test('미완성 제외 + 카운트', () {
      final active = [
        _c('a', canonicalKey: 'k', walk: _px, attack: _px), // 완성
        _c('b', canonicalKey: 'k', walk: _px),              // 미완성
        _c('m'),                                            // mock=완성취급
      ];
      final r = battleDeckFrom(active);
      expect(r.kept.map((c) => c.id), ['a', 'm']);
      expect(r.excludedCount, 1);
    });
    test('완성 4장 미만이면 playable=false', () {
      final active = [
        _c('a', canonicalKey: 'k', walk: _px, attack: _px),
        _c('b', canonicalKey: 'k', walk: _px, attack: _px),
        _c('c', canonicalKey: 'k', walk: _px, attack: _px),
        _c('d', canonicalKey: 'k'), // 미완성
      ];
      expect(battleDeckFrom(active).playable, isFalse);
    });
    test('완성 4장 이상이면 playable=true', () {
      final active = [for (var i = 0; i < 4; i++) _c('m$i')];
      expect(battleDeckFrom(active).playable, isTrue);
    });
  });

  test('kMinBattleDeckSize는 sim handSize와 일치(드리프트 가드)', () {
    expect(kMinBattleDeckSize, BattleConfig.handSize);
  });
}
