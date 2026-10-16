"""The adapter that configures tunedeck_core for this host and binds call()."""

from __future__ import annotations

import importlib.util
import sys
import types
from typing import TYPE_CHECKING, Any

import pytest

from tunedeck_desktop.core_bridge import load_core_call

if TYPE_CHECKING:
    from collections.abc import Mapping
    from pathlib import Path


def _fake_api(monkeypatch: pytest.MonkeyPatch) -> dict[str, Any]:
    seen: dict[str, Any] = {}

    def configure(config: Mapping[str, Any]) -> None:
        seen["config"] = dict(config)

    def call(method: str, params: Mapping[str, Any]) -> dict[str, Any]:
        seen["call"] = (method, dict(params))
        return {"youtube_available": seen["config"]["youtube_available"]}

    api = types.ModuleType("tunedeck_core.api")
    api.configure = configure  # type: ignore[attr-defined]
    api.call = call  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "tunedeck_core", types.ModuleType("x"))
    monkeypatch.setitem(sys.modules, "tunedeck_core.api", api)
    return seen


def test_configures_core_for_desktop(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    seen = _fake_api(monkeypatch)
    core_call = load_core_call(tmp_path / "state", tmp_path / "music")
    assert seen["config"] == {
        "state_dir": str(tmp_path / "state" / "core"),
        "downloads_dir": str(tmp_path / "music"),
        "youtube_available": False,
    }
    assert core_call("capabilities", {}) == {"youtube_available": False}
    assert seen["call"] == ("capabilities", {})


@pytest.mark.skipif(
    importlib.util.find_spec("tunedeck_core") is None, reason="core not installed"
)
def test_real_core_reports_youtube_unavailable(tmp_path: Path) -> None:
    core_call = load_core_call(tmp_path / "state", tmp_path / "music")
    caps = core_call("capabilities", {})
    assert caps["youtube_available"] is False
    refused = core_call("search_music", {"query": "x"})
    assert refused["error"]["code"] == "youtube_unavailable"
