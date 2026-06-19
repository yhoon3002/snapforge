"""canonical_key 정규화(언어무관 슬러그). 순수·결정적. LLM 응답 불신 가드."""
import re

_NON_ALNUM = re.compile(r"[^a-z0-9]+")


def canonical_slug(raw: str) -> str:
    """소문자 영숫자 슬러그. 비ascii(예: café의 é, 한글/이모지) 포함 시 "" (캐시 우회) — 부분 슬러그로 동일 개념이 다른 키 되는 것 방지."""
    s = (raw or "").strip().lower()
    if any(ord(c) > 127 for c in s):
        return ""
    s = _NON_ALNUM.sub("_", s)
    s = re.sub(r"_+", "_", s).strip("_")
    return s
