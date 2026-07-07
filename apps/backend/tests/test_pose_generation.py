from __future__ import annotations

import base64
from datetime import timedelta

import pytest
from fastapi import BackgroundTasks

from app.integrations import fal_gen
from app.models.canonical_item import utcnow
from app.services import canonical_repo as repo
from app.services import pose_pipeline

pytestmark = pytest.mark.asyncio

_CARD = {"name": "바나나", "element": "organic", "attack": 40, "health": 30,
         "speed": 20, "special": 10, "effect": "explode", "rarity": "epic"}


async def _seed(session, *, idle: str | None, status=None):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    vals["sprite_base64"] = idle
    item = await repo.upsert(session, values=vals, force=False)
    if status is not None:
        await repo.set_walk_result(session, item, None, status)
    return await repo.get_by_key(session, "banana")


async def test_set_walk_pending_and_result(session):
    item = await _seed(session, idle="idle")
    now = utcnow()
    await repo.set_walk_pending(session, item, now)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "pending" and got.walk_requested_at is not None
    await repo.set_walk_result(session, got, "SPR", "ready")
    got2 = await repo.get_by_key(session, "banana")
    assert got2.walk_status == "ready" and got2.walk_sprite_base64 == "SPR"


async def test_do_walk_generation_ready(session, monkeypatch):
    item = await _seed(session, idle=base64.standard_b64encode(b"idle").decode())

    async def fake_gen(idle_png, *, seed=1):
        return b"walkraw"

    async def fake_rembg(b):
        return b"walkclean"

    monkeypatch.setattr(pose_pipeline.fal_gen, "generate_walk", fake_gen)
    monkeypatch.setattr(pose_pipeline.fal_bg, "remove_background", fake_rembg)
    monkeypatch.setattr(pose_pipeline, "keep_largest_in_sprite", lambda b: b)

    await pose_pipeline._do_walk_generation(session, item)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "ready"
    assert base64.standard_b64decode(got.walk_sprite_base64) == b"walkclean"


async def test_do_walk_generation_failed_on_exception(session, monkeypatch):
    item = await _seed(session, idle=base64.standard_b64encode(b"idle").decode())

    async def boom(idle_png, *, seed=1):
        raise RuntimeError("fal down")

    monkeypatch.setattr(pose_pipeline.fal_gen, "generate_walk", boom)
    await pose_pipeline._do_walk_generation(session, item)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "failed" and got.walk_sprite_base64 is None


async def test_do_walk_generation_skips_without_idle(session):
    item = await _seed(session, idle=None)
    await pose_pipeline._do_walk_generation(session, item)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status is None  # 킥 안 함(idle 없음)


async def test_request_walk_none_kicks(session, monkeypatch):
    item = await _seed(session, idle="idle")
    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "pending"
    assert len(bg.tasks) == 1
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "pending" and got.walk_requested_at is not None


async def test_request_walk_ready_no_kick(session, monkeypatch):
    item = await _seed(session, idle="idle", status="ready")
    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "ready" and len(bg.tasks) == 0


async def test_request_walk_no_idle_no_kick(session, monkeypatch):
    item = await _seed(session, idle=None)
    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "none" and len(bg.tasks) == 0  # None→"none" 정규화


async def test_request_walk_stale_pending_rekicks(session, monkeypatch):
    """DB-round-tripped(naive) walk_requested_at이 STALE_THRESHOLD보다 오래됨
    → decide_kick의 now-requested_at 뺄셈이 실제로 naive-vs-fresh-aware now를
    섞는 경로를 탄다(request_walk의 tzinfo strip이 없으면 TypeError)."""
    item = await _seed(session, idle="idle")
    old_now = utcnow() - pose_pipeline.STALE_THRESHOLD - timedelta(minutes=1)
    await repo.set_walk_pending(session, item, old_now)
    item = await repo.get_by_key(session, "banana")
    assert item.walk_requested_at.tzinfo is None  # DB round-trip으로 naive 확인
    prev_requested_at = item.walk_requested_at  # request_walk가 item을 in-place로 갱신하므로 미리 스냅샷

    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "pending"
    assert len(bg.tasks) == 1
    got = await repo.get_by_key(session, "banana")
    assert got.walk_requested_at != prev_requested_at  # 재킥으로 갱신됨


async def test_request_walk_fresh_pending_no_rekick(session, monkeypatch):
    """DB-round-tripped(naive) walk_requested_at이 최근 → 재킥하지 않음."""
    item = await _seed(session, idle="idle")
    await repo.set_walk_pending(session, item, utcnow())
    item = await repo.get_by_key(session, "banana")
    assert item.walk_requested_at.tzinfo is None  # DB round-trip으로 naive 확인

    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "pending"
    assert len(bg.tasks) == 0


# --- attack 포즈(fast-follow, T3) --------------------------------------------


async def _seed_attack(session, attack_type: str):
    """banana를 idle 포함으로 시딩 후 attack_type을 병종으로 갱신."""
    item = await _seed(session, idle=base64.standard_b64encode(b"idle").decode())
    item.attack_type = attack_type
    session.add(item)
    await session.commit()
    return await repo.get_by_key(session, "banana")


async def test_pose_instr_attack_melee_wording():
    """S3 전환 — melee: object-정체성 보존(생물화 금지) + 근접 돌진 문구."""
    instr = fal_gen._pose_instr("attack", "melee")
    assert "identical" in instr
    assert "melee" in instr and "lunging" in instr
    assert "object silhouette" in instr and "biological" in instr and "small limbs" in instr


async def test_pose_instr_attack_ranged_wording():
    """S3 전환 — ranged: object-정체성 보존(생물화 금지) + 원거리 발사 문구."""
    instr = fal_gen._pose_instr("attack", "ranged")
    assert "identical" in instr
    assert "ranged" in instr and "firing" in instr
    assert "object silhouette" in instr and "biological" in instr and "small limbs" in instr


async def test_attack_pose_melee_prompt_and_cache(session, monkeypatch):
    """_do_pose_generation(kind="attack")가 generate_pose에 kind·attack_type을
    그대로 전달하고, 결과를 attack_status="ready"로 캐시하는지."""
    item = await _seed_attack(session, "melee")
    captured = {}

    async def fake_gen(kind, idle, attack_type=None, *, seed=1):
        captured["kind"] = kind
        captured["at"] = attack_type
        return b"raw"

    async def fake_rembg(b):
        return b

    monkeypatch.setattr(pose_pipeline.fal_gen, "generate_pose", fake_gen)
    monkeypatch.setattr(pose_pipeline.fal_bg, "remove_background", fake_rembg)
    monkeypatch.setattr(pose_pipeline, "keep_largest_in_sprite", lambda b: b)

    await pose_pipeline._do_pose_generation(session, item, "attack")

    assert captured["kind"] == "attack" and captured["at"] == "melee"
    got = await repo.get_by_key(session, "banana")
    assert got.attack_status == "ready"


async def test_attack_pose_ranged_prompt_and_cache(session, monkeypatch):
    item = await _seed_attack(session, "ranged")
    captured = {}

    async def fake_gen(kind, idle, attack_type=None, *, seed=1):
        captured["kind"] = kind
        captured["at"] = attack_type
        return b"raw"

    async def fake_rembg(b):
        return b

    monkeypatch.setattr(pose_pipeline.fal_gen, "generate_pose", fake_gen)
    monkeypatch.setattr(pose_pipeline.fal_bg, "remove_background", fake_rembg)
    monkeypatch.setattr(pose_pipeline, "keep_largest_in_sprite", lambda b: b)

    await pose_pipeline._do_pose_generation(session, item, "attack")

    assert captured["kind"] == "attack" and captured["at"] == "ranged"
    got = await repo.get_by_key(session, "banana")
    assert got.attack_status == "ready"
