"""Hand a shrink encode to the PC (desktop/tunedeck_desktop/encoder.py) when it answers.

The phone asks `GET /health` with a short timeout. No answer: `encode` returns
None and shrink.py encodes on the phone as before. Every step resumes:

- upload: the PC says how many bytes it holds; the phone sends the rest in CHUNK pieces
- encode: the PC keeps finished segments on disk; the phone polls the state
- fetch:  the phone appends to `<temp>.part` with a Range request

A drop mid-job retries for up to GIVE_UP_S, then returns None (the phone
encodes it itself). The job key hashes the file and the plan, so after a phone
restart the next pass finds the same job on the PC.
"""

from __future__ import annotations

import hashlib
import http.client
import json
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any

TOKEN_HEADER = "X-Tunedeck-Token"  # noqa: S105 - a header name
CHUNK = 4 << 20
HEALTH_TIMEOUT_S = 2.0
TIMEOUT_S = 30.0
POLL_S = 3.0
GIVE_UP_S = 120.0
SAMPLE = 1 << 20
HTTP_PARTIAL = 206


@dataclass(frozen=True)
class Remote:
    """Where the PC encoder listens and its token."""

    url: str
    token: str


class Gone(Exception):
    """The PC stopped answering for longer than GIVE_UP_S."""


def job_key(src: Path, bitrate: int, rate: int, channels: int) -> str:
    """Return the same key for the same file and plan (size + first/last MiB)."""
    size = src.stat().st_size
    digest = hashlib.sha256(f"{size}:{bitrate}:{rate}:{channels}".encode())
    with src.open("rb") as fh:
        digest.update(fh.read(SAMPLE))
        fh.seek(max(0, size - SAMPLE))
        digest.update(fh.read(SAMPLE))
    return digest.hexdigest()[:40]


def _request(
    remote: Remote,
    path: str,
    *,
    data: bytes | None = None,
    headers: dict[str, str] | None = None,
    timeout: float = TIMEOUT_S,
) -> tuple[int, bytes]:
    url = remote.url.rstrip("/") + path
    req = urllib.request.Request(  # noqa: S310 - the user's own http(s) encoder URL
        url,
        data,
        {TOKEN_HEADER: remote.token, **(headers or {})},
        method="PUT" if data is not None else "GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:  # noqa: S310
            return resp.status, resp.read()
    except urllib.error.HTTPError as err:
        return err.code, err.read()


def reachable(remote: Remote) -> bool:
    """Return True when the PC answers /health with the right token."""
    try:
        return _request(remote, "/health", timeout=HEALTH_TIMEOUT_S)[0] == 200  # noqa: PLR2004
    except OSError, ValueError:
        return False


class _Job:
    """One file's trip through the PC; each call retries until GIVE_UP_S of silence."""

    def __init__(self, remote: Remote, key: str) -> None:
        self.remote, self.key, self.last_ok = remote, key, time.monotonic()

    def call(self, path: str, **kw: Any) -> tuple[int, bytes]:
        while True:
            try:
                answer = _request(self.remote, f"/encode/{self.key}{path}", **kw)
            except OSError, ValueError, http.client.HTTPException:
                if time.monotonic() - self.last_ok > GIVE_UP_S:
                    raise Gone from None
                time.sleep(POLL_S)
                continue
            self.last_ok = time.monotonic()
            return answer

    def status(self) -> dict[str, Any]:
        return dict(json.loads(self.call("")[1]))


def encode(remote: Remote, src: Path, temp: Path, plan: tuple[int, int, int]) -> bool | None:
    """Encode `src` into `temp` on the PC: True done, False the PC failed it, None PC gone.

    `plan` is (bitrate bps, sample rate Hz, channels), as the host hook takes them.
    """
    if not reachable(remote):
        return None
    bitrate, rate, channels = plan
    job = _Job(remote, job_key(src, bitrate, rate, channels))
    total = src.stat().st_size
    query = f"total={total}&bitrate={bitrate}&rate={rate}&channels={channels}"
    try:
        status = job.status()
        with src.open("rb") as fh:
            while status["state"] == "upload":
                fh.seek(status["have"])
                code, body = job.call(f"?offset={status['have']}&{query}", data=fh.read(CHUNK))
                status = json.loads(body) if code in {200, 409} else job.status()
        while status["state"] == "encoding":
            time.sleep(POLL_S)
            status = job.status()
        if status["state"] != "done":
            return False
        _fetch(job, temp)
    except Gone:
        return None
    return True


def _fetch(job: _Job, temp: Path) -> None:
    """Stream the result into `<temp>.part`, resuming with Range after a cut; then `temp`."""
    part = temp.with_name(temp.name + ".part")
    while True:
        have = part.stat().st_size if part.is_file() else 0
        url = f"{job.remote.url.rstrip('/')}/encode/{job.key}/out"
        headers = {TOKEN_HEADER: job.remote.token, "Range": f"bytes={have}-"}
        req = urllib.request.Request(url, headers=headers)  # noqa: S310 - the user's encoder URL
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT_S) as resp:  # noqa: S310
                total = int(resp.headers.get("X-Total-Length") or 0)
                with part.open("ab" if resp.status == HTTP_PARTIAL else "wb") as fh:
                    while block := resp.read(CHUNK):
                        fh.write(block)
                        job.last_ok = time.monotonic()
            if part.stat().st_size == total:
                part.replace(temp)
                return
        except OSError, ValueError, http.client.HTTPException:
            if time.monotonic() - job.last_ok > GIVE_UP_S:
                raise Gone from None
            time.sleep(POLL_S)
