"""The adapter that configures tunedeck_core for this host and binds call()."""

from __future__ import annotations

import importlib.util
import shutil
import sys
import time
import types
from typing import TYPE_CHECKING, Any

import pytest

from tunedeck_desktop.core_bridge import load_core_call, resolve, youtube_blocked

if TYPE_CHECKING:
    from collections.abc import Mapping
    from pathlib import Path


def _blocked(_host: str) -> list[str]:
    return ["0.0.0.0", "::"]  # noqa: S104 - a sinkhole, nothing binds


def _open(_host: str) -> list[str]:
    return ["142.250.1.1"]


def _offline(_host: str) -> list[str]:
    raise OSError


def _fake_api(monkeypatch: pytest.MonkeyPatch) -> dict[str, Any]:
    seen: dict[str, Any] = {}

    def configure(config: Mapping[str, Any]) -> None:
        seen["config"] = dict(config)

    def call(method: str, params: Mapping[str, Any]) -> dict[str, Any]:
        seen["call"] = (method, dict(params))
        seen.setdefault("calls", []).append(method)
        return {"youtube_available": seen["config"]["youtube_available"]}

    api = types.ModuleType("tunedeck_core.api")
    api.configure = configure  # type: ignore[attr-defined]
    api.call = call  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "tunedeck_core", types.ModuleType("x"))
    monkeypatch.setitem(sys.modules, "tunedeck_core.api", api)
    return seen


def test_a_blocked_youtube_stays_off(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    seen = _fake_api(monkeypatch)
    core_call = load_core_call(tmp_path / "state", tmp_path / "music", _blocked)
    assert seen["config"] == {
        "state_dir": str(tmp_path / "state" / "core"),
        "downloads_dir": str(tmp_path / "music"),
        "youtube_available": False,
    }
    assert core_call("capabilities", {}) == {"youtube_available": False}
    assert seen["call"] == ("capabilities", {})


@pytest.mark.parametrize(
    ("found", "runtime"),
    [(("deno", "node"), "deno"), (("node",), "node"), ((), None)],
)
def test_an_open_youtube_is_on_and_fetches_ytdlp(
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
    found: tuple[str, ...],
    runtime: str | None,
) -> None:
    seen = _fake_api(monkeypatch)
    monkeypatch.setattr(
        shutil, "which", lambda name: f"/bin/{name}" if name in found else None
    )
    load_core_call(tmp_path / "state", tmp_path / "music", _open)
    config = seen["config"]
    assert config["youtube_available"] is True
    assert config["ytdlp_path"] == str(tmp_path / "state" / "ytdlp" / "yt-dlp.zip")
    assert (tmp_path / "state" / "ytdlp").is_dir()
    assert config.get("js_runtime") == runtime
    assert config.get("js_runtime_path") == (f"/bin/{runtime}" if runtime else None)
    for _ in range(100):
        if seen.get("calls"):
            break
        time.sleep(0.01)
    assert seen["calls"] == ["ytdlp_update"]


def test_only_a_sinkhole_counts_as_a_block() -> None:
    assert youtube_blocked(_blocked)
    assert youtube_blocked(lambda _host: ["127.0.0.1"])
    assert not youtube_blocked(_open)
    assert not youtube_blocked(_offline)
    assert "127.0.0.1" in resolve("127.0.0.1")


@pytest.mark.skipif(
    importlib.util.find_spec("tunedeck_core") is None, reason="core not installed"
)
def test_real_core_reports_youtube_unavailable(tmp_path: Path) -> None:
    core_call = load_core_call(tmp_path / "state", tmp_path / "music", _blocked)
    caps = core_call("capabilities", {})
    assert caps["youtube_available"] is False
    refused = core_call("search_music", {"query": "x"})
    assert refused["error"]["code"] == "youtube_unavailable"
