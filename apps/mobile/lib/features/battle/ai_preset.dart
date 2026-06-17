import '../../data/mock/mock_data.dart';
import 'sim/unit_spec.dart';
import 'unit_adapter.dart';

/// 결정적 AI 덱: mockCollection 뒤 8장(플레이어 기본 덱=앞 8장과 다른 구성).
DeckSpec aiPresetDeck() =>
    toDeckSpec(mockCollection.sublist(mockCollection.length - 8));
