"""canonical_key 정규화(언어무관 슬러그). 순수·결정적. LLM 응답 불신 가드."""
import re

_NON_ALNUM = re.compile(r"[^a-z0-9]+")


def canonical_slug(raw: str) -> str:
    """소문자 영숫자 슬러그. 비ascii/빈 → "" (호출부에서 캐시 우회 신호)."""
    s = (raw or "").strip().lower()
    s = _NON_ALNUM.sub("_", s)
    s = re.sub(r"_+", "_", s).strip("_")
    return s
