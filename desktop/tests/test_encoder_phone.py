"""The phone's client (core remote_shrink.py) against the real PC encoder."""

from __future__ import annotations

import json
import shutil
import subprocess
import threading
from typing import TYPE_CHECKING

import pytest
from tunedeck_core import remote_shrink as rs

from tunedeck_desktop import encoder as enc

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

TOKEN = "phone-token"  # noqa: S105 - fixed test token
PLAN = (12000, 16000, 1)
pytestmark = pytest.mark.skipif(shutil.which("ffmpeg") is None, reason="needs ffmpeg")


@pytest.fixture
def src(tmp_path: Path) -> Path:
    """Return a 25 s AAC .m4a (three 10 s segments)."""
    path = tmp_path / "in.m4a"
    tone = ["-f", "lavfi", "-i", "sine=frequency=440:duration=25"]
    subprocess.run(
        ["ffmpeg", "-nostdin", "-loglevel", "error", *tone, "-c:a", "aac", str(path)],
        check=True,
    )
    return path


@pytest.fixture
def pc(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> Iterator[tuple[rs.Remote, enc.Encoder]]:
    """Serve a PC encoder (10 s segments) and point a Remote at it."""
    monkeypatch.setattr(enc, "SEGMENT_S", 10)
    monkeypatch.setattr(rs, "POLL_S", 0.05)
    monkeypatch.setattr(rs, "CHUNK", 64 << 10)
    encoder = enc.Encoder(tmp_path / "jobs")
    srv = enc.EncoderServer(("127.0.0.1", 0), encoder, TOKEN)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    yield rs.Remote(f"http://127.0.0.1:{srv.server_address[1]}", TOKEN), encoder
    srv.shutdown()
    srv.server_close()


def _length(path: Path) -> float:
    probe = ["ffprobe", "-v", "error", "-show_entries", "format=duration"]
    out = subprocess.run(
        [*probe, "-of", "csv=p=0", str(path)],
        capture_output=True,
        check=True,
        text=True,
    )
    return float(out.stdout)


def test_the_pc_encodes_and_the_phone_gets_an_opus_m4a(
    pc: tuple[rs.Remote, enc.Encoder], src: Path, tmp_path: Path
) -> None:
    out = tmp_path / "out.m4a"
    assert rs.encode(pc[0], src, out, PLAN) is True
    assert out.read_bytes()[4:8] == b"ftyp"
    assert abs(_length(out) - 25) < 0.5
    assert not out.with_name("out.m4a.part").exists()


def test_a_half_upload_and_a_cut_fetch_carry_on(
    pc: tuple[rs.Remote, enc.Encoder], src: Path, tmp_path: Path
) -> None:
    remote, encoder = pc
    key = rs.job_key(src, *PLAN)
    data = src.read_bytes()
    # The phone died half way through the upload last time.
    job = encoder.job(key)
    job.mkdir()
    plan = dict(zip(("bitrate", "rate", "channels"), PLAN, strict=True))
    (job / "meta.json").write_text(json.dumps({**plan, "total": len(data)}))
    (job / "src").write_bytes(data[: len(data) // 2])
    first = tmp_path / "first.m4a"
    assert rs.encode(remote, src, first, PLAN) is True
    assert (job / "src").read_bytes() == data  # only the second half was sent
    # A second phone pass of the same file: its fetch was cut after 100 bytes.
    out = tmp_path / "out.m4a"
    out.with_name("out.m4a.part").write_bytes(first.read_bytes()[:100])
    assert rs.encode(remote, src, out, PLAN) is True
    assert out.read_bytes() == first.read_bytes()


def test_no_pc_means_the_phone_encodes(src: Path, tmp_path: Path) -> None:
    gone = rs.Remote("http://127.0.0.1:9", TOKEN)
    assert rs.encode(gone, src, tmp_path / "o.m4a", PLAN) is None


def test_a_wrong_token_is_not_a_pc(
    pc: tuple[rs.Remote, enc.Encoder], src: Path, tmp_path: Path
) -> None:
    wrong = rs.Remote(pc[0].url, "nope")
    assert rs.encode(wrong, src, tmp_path / "o.m4a", PLAN) is None


def test_the_pc_going_quiet_hands_the_job_back(
    pc: tuple[rs.Remote, enc.Encoder],
    src: Path,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    remote, _ = pc
    monkeypatch.setattr(rs, "GIVE_UP_S", 0.2)
    real = rs._request  # noqa: SLF001 - cut the connection after /health
    seen: list[str] = []

    def flaky(remote: rs.Remote, path: str, **kw: object) -> tuple[int, bytes]:
        del kw
        seen.append(path)
        if path == "/health":
            return real(remote, path, timeout=1.0)
        raise ConnectionResetError

    monkeypatch.setattr(rs, "_request", flaky)
    assert rs.encode(remote, src, tmp_path / "o.m4a", PLAN) is None
    assert len(seen) > 2  # it retried before giving up
