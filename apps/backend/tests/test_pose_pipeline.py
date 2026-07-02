from datetime import datetime, timedelta, timezone

from app.services.pose_pipeline import decide_kick, STALE_THRESHOLD

_NOW = datetime(2026, 7, 2, 12, 0, 0, tzinfo=timezone.utc)


def test_none_status_kicks():
    assert decide_kick(None, None, _NOW) is True
    assert decide_kick("none", None, _NOW) is True


def test_ready_does_not_kick():
    assert decide_kick("ready", _NOW, _NOW) is False


def test_failed_kicks():
    assert decide_kick("failed", _NOW - timedelta(minutes=1), _NOW) is True


def test_fresh_pending_does_not_kick():
    assert decide_kick("pending", _NOW - timedelta(minutes=1), _NOW) is False


def test_stale_pending_kicks():
    assert decide_kick("pending", _NOW - (STALE_THRESHOLD + timedelta(minutes=1)),
                       _NOW) is True


def test_pending_without_timestamp_kicks():
    # 비정상(pending인데 시각 없음) → 재킥 허용.
    assert decide_kick("pending", None, _NOW) is True


def test_stale_threshold_is_20_minutes():
    assert STALE_THRESHOLD == timedelta(minutes=20)
