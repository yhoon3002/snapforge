import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/card_gen_service.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  test('응답 JSON → OwnedCard 매핑(원소·효과·rarity·artBytes 디코드)', () {
    final json = jsonDecode('''
      {"name":"머그컵 골렘","element":"mineral",
       "attack":40,"health":30,"speed":20,"special":10,
       "effect":"shield","rarity":"rare","spriteBase64":"aGVsbG8="}''')
        as Map<String, dynamic>;
    final c = ownedCardFromResponse(json, id: 'gen-7');
    expect(c.id, 'gen-7');
    expect(c.name, '머그컵 골렘');
    expect(c.element, CardElement.mineral);
    expect(c.effect, EffectId.shield);
    expect(c.rarity, CardRarity.rare);
    expect(c.deckCost, 6); // 40/30/20/10 + shield → costFromStats=6 (티어형 CV)
    expect(c.attack, 40);
    expect(c.artBytes, isNotNull);
    expect(utf8.decode(c.artBytes!), 'hello'); // base64 디코드
    expect(c.attackType, AttackType.melee); // 응답에 attackType 키 없음→기본 melee
  });

  test('응답 JSON attackType 파싱: ranged', () {
    final json = jsonDecode('''
      {"name":"활","element":"organic",
       "attack":40,"health":30,"speed":20,"special":10,
       "effect":"none","rarity":"rare","attackType":"ranged"}''')
        as Map<String, dynamic>;
    final c = ownedCardFromResponse(json, id: 'gen-8');
    expect(c.attackType, AttackType.ranged);
  });

  test('recognize 응답 파싱: hit + card', () {
    final hit = parseRecognize(jsonDecode('''
      {"status":"hit","canonicalKey":"banana",
       "card":{"name":"바나나","element":"organic","attack":40,"health":30,
       "speed":20,"special":10,"effect":"explode","rarity":"epic",
       "spriteBase64":"aGVsbG8="}}''') as Map<String, dynamic>);
    expect(hit.status, 'hit');
    expect(hit.card!.artBytes, isNotNull);
    expect(hit.canonicalKey, 'banana');
  });

  test('recognize 응답 파싱: retake → card null + message', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"retake","card":null,"canonicalKey":"",
       "message":"물체가 잘 안 보여요"}''') as Map<String, dynamic>);
    expect(r.status, 'retake');
    expect(r.card, isNull);
    expect(r.message, '물체가 잘 안 보여요');
  });

  test('recognize 파싱: card null인 미지 상태 → retake로 안전 매핑(크래시 방지)', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"nsfw","card":null}''') as Map<String, dynamic>);
    expect(r.status, 'retake'); // capture_screen이 r.card!를 만지지 않음
    expect(r.card, isNull);
    expect(r.message, isNotNull);
  });

  test('recognize 파싱: description이 raw에 실려 왕복', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"miss","canonicalKey":"banana","description":"yellow banana",
       "card":{"name":"바나나","element":"organic","attack":40,"health":30,
       "speed":20,"special":10,"effect":"explode","rarity":"epic"}}''')
        as Map<String, dynamic>);
    expect(r.description, 'yellow banana');
    expect(r.raw['description'], 'yellow banana'); // generate-art 핸드오프
  });

  test('recognize 파싱: card의 attackType이 raw에 실려 generate-art로 왕복(스프레드 핸드오프)', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"miss","canonicalKey":"banana","description":"yellow banana",
       "card":{"name":"바나나","element":"organic","attack":40,"health":30,
       "speed":20,"special":10,"effect":"explode","rarity":"epic",
       "attackType":"ranged"}}''')
        as Map<String, dynamic>);
    expect(r.card!.attackType, AttackType.ranged); // recognize 응답 자체도 파싱됨
    expect(r.raw['attackType'], 'ranged'); // {...card} 스프레드가 그대로 전파
  });

  test('parseRecognize carries 3 cosmetic fields into raw', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"miss",
       "card":{"name":"x","element":"metal","attack":25,"health":25,"speed":25,
                "special":25,"effect":"none","rarity":"common"},
       "canonicalKey":"mug","description":"a mug",
       "typicalShape":"a mug body","geometryStyle":"shape_description",
       "temperament":"good"}''') as Map<String, dynamic>);
    expect(r.raw['typicalShape'], 'a mug body');
    expect(r.raw['geometryStyle'], 'shape_description');
    expect(r.raw['temperament'], 'good');
  });

  test('parseRecognize carries visualFeatures into raw (round-trip 생존)', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"miss",
       "card":{"name":"x","element":"metal","attack":25,"health":25,"speed":25,
                "special":25,"effect":"none","rarity":"common"},
       "canonicalKey":"banana","description":"a banana",
       "typicalShape":"a curved body","geometryStyle":"shape_description",
       "temperament":"good","visualFeatures":"yellow skin, brown speckles"}''')
        as Map<String, dynamic>);
    expect(r.visualFeatures, 'yellow skin, brown speckles');
    expect(r.raw['visualFeatures'], 'yellow skin, brown speckles'); // generate-art 핸드오프
  });

  test('generate-art 카드 빌드: 인식 canonicalKey 전파(MISS도 walk 가능)', () {
    // MISS 인식 — recognize가 canonicalKey를 실어 보냄
    final r = parseRecognize(jsonDecode('''
      {"status":"miss","canonicalKey":"banana","description":"yellow banana",
       "card":{"name":"바나나","element":"organic","attack":40,"health":30,
       "speed":20,"special":10,"effect":"explode","rarity":"epic"}}''')
        as Map<String, dynamic>);
    // generate-art 응답: 스프라이트 생성됨, canonicalKey는 바디에 없음(인식에서 전파해야)
    final artJson = jsonDecode('''
      {"name":"바나나","element":"organic","attack":40,"health":30,
       "speed":20,"special":10,"effect":"explode","rarity":"epic",
       "spriteBase64":"aGVsbG8="}''') as Map<String, dynamic>;
    final card = ownedCardFromGenerateArt(artJson, r);
    expect(card.canonicalKey, 'banana'); // 전파 → ensureWalk가 generate-pose 호출 가능
    expect(card.id, r.card!.id); // 기존 id 유지
    expect(card.artBytes, isNotNull); // 생성 스프라이트 유지
  });
}
