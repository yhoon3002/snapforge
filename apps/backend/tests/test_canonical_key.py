from app.services.canonical_key import canonical_slug

def test_basic_lower_and_underscore():
    assert canonical_slug("Coffee Mug") == "coffee_mug"
    assert canonical_slug("coffee-mug.") == "coffee_mug"
    assert canonical_slug("  Wrist-Watch  ") == "wrist_watch"

def test_collapse_and_trim():
    assert canonical_slug("a   b__c--") == "a_b_c"
    assert canonical_slug("banana") == "banana"

def test_empty_or_non_ascii_returns_empty():
    assert canonical_slug("") == ""
    assert canonical_slug("물병🍶") == ""
    assert canonical_slug("   ") == ""
    assert canonical_slug("café") == ""  # 부분 비ascii도 우회
