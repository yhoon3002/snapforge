from datetime import datetime, timedelta, timezone

from app.services.pose_pipeline import decide_kick, STALE_THRESHOLD, POSE_MAX_RETRIES

_NOW = datetime(2026, 7, 2, 12, 0, 0, tzinfo=timezone.utc)


def test_none_kicks():
    assert decide_kick(None, None, _NOW, 0) is True
    assert decide_kick("none", None, _NOW, 0) is True


def test_ready_skips():
    assert decide_kick("ready", _NOW, _NOW, 0) is False


def test_failed_under_max_kicks():
    assert decide_kick("failed", _NOW - timedelta(minutes=1), _NOW,
                       POSE_MAX_RETRIES - 1) is True


def test_failed_at_max_stops():
    assert decide_kick("failed", _NOW - timedelta(minutes=1), _NOW,
                       POSE_MAX_RETRIES) is False


def test_fresh_pending_skips():
    assert decide_kick("pending", _NOW - timedelta(minutes=1), _NOW, 0) is False


def test_stale_pending_kicks():
    assert decide_kick("pending", _NOW - (STALE_THRESHOLD + timedelta(minutes=1)),
                       _NOW, 0) is True


def test_pending_no_requested_at_kicks():
    assert decide_kick("pending", None, _NOW, 0) is True


def test_stale_threshold_is_20_minutes():
    assert STALE_THRESHOLD == timedelta(minutes=20)
