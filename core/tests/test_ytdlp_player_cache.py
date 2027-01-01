"""yt-dlp's parsed player script: stored between songs, old copies deleted."""

from __future__ import annotations

import os
import sys
from pathlib import Path
from types import ModuleType

import pytest

from tests.conftest import YdlState, make_fake_module
from tunedeck_core import ytdlp_player_cache as pc
from tunedeck_core import ytdlp_runtime as rt


class _Solver:
    _ENABLE_PREPROCESSED_PLAYER_CACHE = False


def _fake_solver(monkeypatch: pytest.MonkeyPatch, solver: type | None) -> None:
    module = ModuleType(pc._SOLVER)
    if solver is not None:
        module.EJSBaseJCP = solver  # type: ignore[attr-defined]
    parts = pc._SOLVER.split(".")
    for i in range(1, len(parts)):
        name = ".".join(parts[:i])
        monkeypatch.setitem(sys.modules, name, ModuleType(name))
    monkeypatch.setitem(sys.modules, pc._SOLVER, module)


def _player(cachedir: Path, name: str, version: str, age: int) -> Path:
    path = cachedir / "challenge-solver" / f"player,3Ahttps,3A,2F,2Fx,2F{name}.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f'{{"yt-dlp_version": "{version}", "data": "{"x" * 500}"}}')
    os.utime(path, (1_000_000 - age, 1_000_000 - age))
    return path


def test_real_ytdlp_still_has_the_switch(monkeypatch: pytest.MonkeyPatch) -> None:
    solver = pytest.importorskip(pc._SOLVER).EJSBaseJCP
    monkeypatch.setattr(solver, "_ENABLE_PREPROCESSED_PLAYER_CACHE", False)
    assert pc.switch_on()
    assert solver._ENABLE_PREPROCESSED_PLAYER_CACHE is True


def test_a_ytdlp_without_the_switch_is_left_alone(monkeypatch: pytest.MonkeyPatch) -> None:
    _fake_solver(monkeypatch, None)
    assert not pc.switch_on()
    _fake_solver(monkeypatch, type("Renamed", (), {}))
    assert not pc.switch_on()


def test_prune_keeps_the_newest_of_this_version(tmp_path: Path) -> None:
    mine = [_player(tmp_path, f"p{i}", "2026.12.12", age=i) for i in range(pc.KEEP + 2)]
    other = _player(tmp_path, "old", "2026.11.01", age=0)
    script = tmp_path / "challenge-solver" / "core.json"
    script.write_text('{"yt-dlp_version": "2026.11.01", "data": 1}')
    pc.prune(str(tmp_path), "2026.12.12")
    assert [p.exists() for p in mine] == [True] * pc.KEEP + [False] * 2
    assert not other.exists()
    assert script.exists()
    pc.prune(str(tmp_path / "missing"), "2026.12.12")


def test_every_extraction_uses_the_stored_script(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    solver = type("Solver", (_Solver,), {})
    _fake_solver(monkeypatch, solver)
    stale = _player(tmp_path, "old", "1999.01.01", age=0)
    state = YdlState(extractor=lambda _y, _u, _d: {"url": "https://x/a", "ext": "m4a"})
    config = rt.YtdlpConfig(cachedir=str(tmp_path))
    rt.YtdlpRuntime(make_fake_module(state), config, None).extract_audio("v")
    assert solver._ENABLE_PREPROCESSED_PLAYER_CACHE is True  # type: ignore[attr-defined]
    assert not stale.exists()
