"""The PC shrink encoder: resumable upload, segment-resumed encode, Range fetch."""

from __future__ import annotations

import json
import shutil
import subprocess
import threading
import time
import urllib.error
import urllib.request
from typing import TYPE_CHECKING, Any

import pytest

from tunedeck_desktop import encoder as enc

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

TOKEN = "enc-token"  # noqa: S105 - fixed test token
KEY = "ab" * 16
PLAN = {"bitrate": 12000, "rate": 16000, "channels": 1}
pytestmark = pytest.mark.skipif(shutil.which("ffmpeg") is None, reason="needs ffmpeg")


@pytest.fixture(scope="module")
def audio(tmp_path_factory: pytest.TempPathFactory) -> bytes:
    """Return a 25 s AAC .m4a (three 10 s segments when SEGMENT_S is 10)."""
    path = tmp_path_factory.mktemp("a") / "in.m4a"
    tone = ["-f", "lavfi", "-i", "sine=frequency=440:duration=25"]
    subprocess.run(
        ["ffmpeg", "-nostdin", "-loglevel", "error", *tone, "-c:a", "aac", str(path)],
        check=True,
    )
    return path.read_bytes()


@pytest.fixture
def server(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> Iterator[tuple[str, enc.Encoder]]:
    """Serve an encoder with 10 s segments on a free loopback port."""
    monkeypatch.setattr(enc, "SEGMENT_S", 10)
    encoder = enc.Encoder(tmp_path / "jobs")
    srv = enc.EncoderServer(("127.0.0.1", 0), encoder, TOKEN)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{srv.server_address[1]}", encoder
    srv.shutdown()
    srv.server_close()


def call(
    url: str, method: str = "GET", data: bytes | None = None, token: str = TOKEN
) -> tuple[int, Any]:
    req = urllib.request.Request(url, data, {enc.TOKEN_HEADER: token}, method=method)
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            body = resp.read()
            return resp.status, json.loads(body) if body[:1] == b"{" else body
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read())


def put(base: str, audio: bytes, offset: int, chunk: bytes) -> tuple[int, Any]:
    query = "&".join(f"{k}={v}" for k, v in {**PLAN, "total": len(audio)}.items())
    return call(f"{base}/encode/{KEY}?offset={offset}&{query}", "PUT", chunk)


def wait_done(base: str) -> dict[str, Any]:
    for _ in range(300):
        _, status = call(f"{base}/encode/{KEY}")
        if status["state"] in {"done", "failed"}:
            return dict(status)
        time.sleep(0.05)
    raise AssertionError(status)


def test_a_wrong_token_gets_nothing(server: tuple[str, enc.Encoder]) -> None:
    assert call(f"{server[0]}/health", token="nope")  # noqa: S106 - a wrong token on purpose[0] == 403
    assert call(f"{server[0]}/health") == (200, {"ok": True})


def test_an_upload_resumes_where_the_pc_stopped(
    server: tuple[str, enc.Encoder], audio: bytes
) -> None:
    base, _ = server
    half = len(audio) // 2
    assert put(base, audio, 0, audio[:half]) == (200, {"have": half, "state": "upload"})
    # The phone lost the reply and resends from 0: the PC says where it is.
    code, status = put(base, audio, 0, audio[:half])
    assert (code, status["have"]) == (409, half)
    assert put(base, audio, half, audio[half:])[1]["state"] == "encoding"
    assert wait_done(base)["state"] == "done"
    code, out = call(f"{base}/encode/{KEY}/out")
    assert code == 200
    assert out[4:8] == b"ftyp"
    req = urllib.request.Request(
        f"{base}/encode/{KEY}/out",
        headers={enc.TOKEN_HEADER: TOKEN, "Range": "bytes=100-"},
    )
    with urllib.request.urlopen(req, timeout=10) as resp:
        assert resp.status == 206
        assert resp.read() == out[100:]


def test_a_restart_keeps_the_finished_segments(
    server: tuple[str, enc.Encoder], audio: bytes
) -> None:
    base, encoder = server
    job = encoder.job(KEY)
    job.mkdir()
    (job / "meta.json").write_text(json.dumps({**PLAN, "total": len(audio)}))
    (job / "src").write_bytes(audio)
    (job / "seg-1.part").write_bytes(b"cut off mid-write")

    (job / "seg-0.ogg").write_bytes(b"")  # stands in for a finished segment

    # A fresh encoder over the same dir (the PC came back) picks the job up.
    encoder.status(KEY)
    status = wait_done(base)
    # seg-0 (empty) was reused, not redone, so the join fails: proof of the resume.
    assert status["state"] == "failed"
    assert (job / "seg-0.ogg").read_bytes() == b""
    assert (job / "seg-1.ogg").stat().st_size > 0
    assert not (job / "seg-1.part").exists()


def test_old_jobs_are_swept(tmp_path: Path) -> None:
    encoder = enc.Encoder(tmp_path / "jobs")
    encoder.job(KEY).mkdir()
    encoder.sweep(now=time.time() + enc.KEEP_S + 60)
    assert not encoder.job(KEY).exists()


def test_the_token_is_made_once(tmp_path: Path) -> None:
    first = enc.token(tmp_path / "st")
    assert enc.token(tmp_path / "st") == first
    assert ((tmp_path / "st" / "encode_token").stat().st_mode & 0o777) == 0o600
