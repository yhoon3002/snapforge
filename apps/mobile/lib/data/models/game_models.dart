import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'attack_type.dart';
import 'card_element.dart';
import 'effect_id.dart';
export 'attack_type.dart';
export 'card_element.dart';
export 'effect_id.dart';

/// 전투 덱은 8장 고정. 백엔드 MAX_DECK_SIZE=8 미러.
const int kMaxDeckSize = 8;

/// 덱 예산 상한.
const int kDeckBudgetMax = 40; // 8장 × 실물 평균 cost ~5(드라이런). CR 문법(사이클+주력+윈컨) 전 아키타입 성립, 무사이클 중헤비 스택(44+) 차단. (명시4 재산정 2026-07-28)
// TODO(balance-명시4): 티어형 전환 후 실사진 실분포 확인 시 재산정 — 지금 변경 금지.

/// 전투 성립 최소 장수 = BattleConfig.handSize(현재 4). 이 값 미만이면 손패를 못 채워 전투 불가.
/// (sim import 회피 위해 여기 상수로 두고, 드리프트는 가드 테스트로 방지.)
const int kMinBattleDeckSize = 4;

Color colorForElement(CardElement e) {
  switch (e) {
    case CardElement.metal:
      return const Color(0xFF9A9A92);
    case CardElement.organic:
      return const Color(0xFF639922);
    case CardElement.liquid:
      return const Color(0xFF378ADD);
    case CardElement.electronic:
      return const Color(0xFFEF9F27);
    case CardElement.mineral:
      return const Color(0xFF7F77DD);
  }
}

String labelForAttackType(AttackType t) {
  switch (t) {
    case AttackType.melee:
      return '근접';
    case AttackType.ranged:
      return '원거리';
  }
}

IconData iconForAttackType(AttackType t) {
  switch (t) {
    case AttackType.melee:
      return Icons.sports_martial_arts;
    case AttackType.ranged:
      return Icons.gps_fixed;
  }
}

Color colorForAttackType(AttackType t) {
  switch (t) {
    case AttackType.melee:
      return const Color(0xFFE0733A); // 주황(terracotta) — 원소색과 구분
    case AttackType.ranged:
      return const Color(0xFF2BB3A3); // 청록
  }
}

class CardSummary {
  final String name;
  final CardElement element;
  final IconData icon; // 임시 아이콘 (추후 생성 아트 이미지로 교체)
  const CardSummary(
      {required this.name, required this.element, required this.icon});
}

class DeckSummary {
  final String name;
  final int budgetUsed;
  final int budgetMax;
  final List<CardSummary> cards;
  const DeckSummary({
    required this.name,
    required this.budgetUsed,
    required this.budgetMax,
    required this.cards,
  });
}

class PlayerProfile {
  final int trophies;
  final int crystals;
  final String rankTier;
  final double rankProgress; // 0.0 ~ 1.0
  const PlayerProfile({
    required this.trophies,
    required this.crystals,
    required this.rankTier,
    required this.rankProgress,
  });
}

String labelForElement(CardElement e) {
  switch (e) {
    case CardElement.metal:
      return '금속';
    case CardElement.organic:
      return '유기물';
    case CardElement.liquid:
      return '액체';
    case CardElement.electronic:
      return '전자';
    case CardElement.mineral:
      return '광물';
  }
}

enum CardRarity { common, rare, epic, legendary }

String labelForRarity(CardRarity r) {
  switch (r) {
    case CardRarity.common:
      return '커먼';
    case CardRarity.rare:
      return '레어';
    case CardRarity.epic:
      return '에픽';
    case CardRarity.legendary:
      return '레전더리';
  }
}

/// 스탯 파생 배치/덱 코스트(1–9). 결정적. rarity 무관(코스메틱).
/// 백엔드 conversion/rulebook.compute_cost(T3에서 구현)와 동일 연산순서·round-half-up.
/// 파리티 픽스처: docs/superpowers/balance_cost_parity.json (양쪽 테스트가 로드).
/// 티어형(B): 서버 정규화가 cv를 코스트별 cv_target(20+15·(c−1−bump))에 양자화하므로
/// 이 재계산은 by construction 으로 서버 분류와 일치. (스펙 2026-07-20-cost-spectrum-tier-b)
int costFromStats(int attack, int health, int speed, int special, EffectId effect) {
  final wSp = effect == EffectId.none ? 0.2 : 0.4;
  final cv = attack + health + 0.5 * speed + wSp * special;
  const cvMin = 20.0, cvMax = 140.0;
  final bump = (effect == EffectId.explode || effect == EffectId.shield) ? 1 : 0;
  final raw = 1 + 8 * (cv - cvMin) / (cvMax - cvMin) + bump;
  return (raw + 0.5).floor().clamp(1, 9); // round-half-up, 파리티
}

Color colorForRarity(CardRarity r) {
  switch (r) {
    case CardRarity.common:
      return const Color(0xFF888780);
    case CardRarity.rare:
      return const Color(0xFF378ADD);
    case CardRarity.epic:
      return const Color(0xFF7F77DD);
    case CardRarity.legendary:
      return const Color(0xFFEF9F27);
  }
}

class RevealedCard {
  final String name;
  final CardElement element;
  final CardRarity rarity;
  final String effectName;
  final String effectDesc;
  final int attack;
  final int health;
  final int speed;
  final int special; // 4스탯 합 = 100
  const RevealedCard({
    required this.name,
    required this.element,
    required this.rarity,
    required this.effectName,
    required this.effectDesc,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
  });
}

class OwnedCard {
  final String id;
  final String name;
  final CardElement element;
  final CardRarity rarity;
  final IconData icon;
  final int level;
  final int attack;
  final int health;
  final int speed;
  final int special;
  final String effectName;
  final String effectDesc;
  final EffectId effect; // 시뮬 효과 ability(사이클 C)
  final Uint8List? artBytes; // 생성 스프라이트(null→icon 폴백)
  final Uint8List? walkArtBytes; // 걷기 포즈(C, null→idle+bob/sway 폴백)
  final Uint8List? attackArtBytes; // 공격 포즈(fast-follow, null→idle/walk 폴백)
  final String canonicalKey; // 서버 canonical_item 슬러그(미래 dedup/서버스왑 키; 지금 dedup 미구현)
  final AttackType attackType; // 병종(사거리 확장 v1). 기본 melee — 가산 축.
  const OwnedCard({
    required this.id,
    required this.name,
    required this.element,
    required this.rarity,
    required this.icon,
    required this.level,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
    required this.effectName,
    required this.effectDesc,
    this.effect = EffectId.none,
    this.artBytes,
    this.walkArtBytes,
    this.attackArtBytes,
    this.canonicalKey = '',
    this.attackType = AttackType.melee,
  });

  /// 스탯 파생 덱 코스트(1–9). rarity는 코스메틱 전용.
  int get deckCost => costFromStats(attack, health, speed, special, effect);

  /// 포즈(walk/attack) 세팅용(set-only; 지우지 않음). 나머지 필드 보존.
  OwnedCard copyWith(
          {Uint8List? walkArtBytes, Uint8List? attackArtBytes, AttackType? attackType}) =>
      OwnedCard(
        id: id, name: name, element: element, rarity: rarity, icon: icon,
        level: level, attack: attack, health: health, speed: speed,
        special: special, effectName: effectName, effectDesc: effectDesc,
        effect: effect, artBytes: artBytes, canonicalKey: canonicalKey,
        walkArtBytes: walkArtBytes ?? this.walkArtBytes,
        attackArtBytes: attackArtBytes ?? this.attackArtBytes,
        attackType: attackType ?? this.attackType,
      );

  /// 재생성: 새 idle artBytes + 포즈 바이트 null(→ motionPending → 재편성 게이트 + ensurePose 재킥).
  /// copyWith는 artBytes 세팅/null-clear를 지원하지 않으므로(포즈 set-only 전용) 전체 생성자로 별도 정의.
  OwnedCard withRegeneratedArt(Uint8List artBytes) => OwnedCard(
        id: id, name: name, element: element, rarity: rarity, icon: icon,
        level: level, attack: attack, health: health, speed: speed,
        special: special, effectName: effectName, effectDesc: effectDesc,
        effect: effect, artBytes: artBytes, canonicalKey: canonicalKey,
        attackType: attackType, walkArtBytes: null, attackArtBytes: null,
      );

  /// 영속화용 메타(artBytes·icon 제외 — 이미지는 별도 파일, icon은 고정 폴백).
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'element': element.name,
        'rarity': rarity.name,
        'level': level,
        'attack': attack,
        'health': health,
        'speed': speed,
        'special': special,
        'effectName': effectName,
        'effectDesc': effectDesc,
        'effect': effect.name,
        'canonicalKey': canonicalKey,
        'attackType': attackType.name,
      };

  /// 메타 + (선택)이미지 바이트 → OwnedCard. enum은 이름 매칭(unknown→기본값).
  factory OwnedCard.fromJson(Map<String, dynamic> j,
          {Uint8List? artBytes, Uint8List? walkArtBytes, Uint8List? attackArtBytes}) =>
      OwnedCard(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        element: _enumByName(CardElement.values, j['element'], CardElement.metal),
        rarity: _enumByName(CardRarity.values, j['rarity'], CardRarity.common),
        icon: Icons.auto_awesome, // 촬영 카드 고정 폴백(IconData 미저장)
        level: (j['level'] as num?)?.toInt() ?? 1,
        attack: (j['attack'] as num?)?.toInt() ?? 25,
        health: (j['health'] as num?)?.toInt() ?? 25,
        speed: (j['speed'] as num?)?.toInt() ?? 25,
        special: (j['special'] as num?)?.toInt() ?? 25,
        effectName: j['effectName'] as String? ?? '',
        effectDesc: j['effectDesc'] as String? ?? '',
        effect: _enumByName(EffectId.values, j['effect'], EffectId.none),
        canonicalKey: j['canonicalKey'] as String? ?? '',
        attackType: _enumByName(AttackType.values, j['attackType'], AttackType.melee),
        artBytes: artBytes,
        walkArtBytes: walkArtBytes,
        attackArtBytes: attackArtBytes,
      );
}

/// canonical 매칭 카드인데 walk/attack 포즈 중 하나라도 아직 없으면 true(백엔드 비동기 생성 대기중).
/// mock/구카드(canonicalKey 빈 문자열)는 모션 대상이 아니므로 항상 false. 렌더 전용(로컬 바이트 유무만, 폴링 0).
bool motionPending(OwnedCard c) =>
    c.canonicalKey.isNotEmpty && (c.walkArtBytes == null || c.attackArtBytes == null);

/// 포즈(kind: 'walk' | 'attack')별 로컬 스프라이트 보유 여부. 'attack'만 attackArtBytes, 그 외는 walk 폴백.
bool poseReady(OwnedCard c, String kind) =>
    kind == 'attack' ? c.attackArtBytes != null : c.walkArtBytes != null;

/// 편성 가능 = 모션 완성(또는 mock/프리셋 예외). motionPending의 반대 — 단일 판정 소스.
bool equipReady(OwnedCard c) => !motionPending(c);

/// 이름으로 enum 찾기(unknown→fallback, throw 없음). 인덱스 의존 회피.
T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}
