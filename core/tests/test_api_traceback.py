"""Every handler failure that becomes an error reply leaves a traceback on stderr.

Chaquopy routes Python stderr to logcat (tag python.stderr), which the app's
diagnostics report reads back with `logcat --pid`.
"""

from __future__ import annotations

import pytest

from tests.conftest import World
from tunedeck_core import api


def test_bad_params_reply_prints_traceback(
    world: World, capsys: pytest.CaptureFixture[str]
) -> None:
    world.configure()
    out = api.call("rss_subscribe", {})
    assert out["error"]["code"] == "bad_params"
    err = capsys.readouterr().err
    assert "tunedeck core: rss_subscribe failed (bad_params)" in err
    assert "Traceback (most recent call last)" in err
    assert "BadParams" in err


def test_unexpected_exception_prints_traceback(
    world: World, capsys: pytest.CaptureFixture[str], monkeypatch: pytest.MonkeyPatch
) -> None:
    world.configure()

    def boom(_core: object, _params: object) -> dict[str, object]:
        msg = "kaput"
        raise RuntimeError(msg)

    monkeypatch.setitem(api.METHODS, "settings_get", api.Method(boom, needs_youtube=False))
    out = api.call("settings_get", {"secret": "never-printed"})
    assert out["error"] == {"code": "internal", "message": "RuntimeError: kaput"}
    err = capsys.readouterr().err
    assert "tunedeck core: settings_get failed (internal)" in err
    assert "RuntimeError: kaput" in err
    assert "never-printed" not in err


def test_success_prints_nothing(world: World, capsys: pytest.CaptureFixture[str]) -> None:
    world.configure()
    assert "error" not in api.call("settings_get", {})
    assert capsys.readouterr().err == ""
