"""The PC's shrink encoder: the phone hands it downloads to re-encode to Opus.

The phone (core shrink.py) tries this first and encodes on its own when the PC
does not answer. Everything a job needs lives on disk under `jobs_dir/<key>/`,
so a PC restart, a lost connection or a phone restart resumes it:

- `meta.json`  the plan (bitrate, rate, channels) and the source size
- `src`        the upload so far; a PUT appends at its current size
- `seg-N.ogg`  one SEGMENT_S slice of audio each, written whole or not at all
- `out.m4a`    the joined result; the phone fetches it with Range

`key` is the phone's hash of the file and its plan, so the same file asks for
the same job again. Each request needs the token (TOKEN_HEADER).

    GET  /health                       {"ok": true}
    GET  /encode/<key>                 {"have": bytes, "state": ...}
    PUT  /encode/<key>?offset=N&...    append a chunk; 409 + "have" on a gap
    GET  /encode/<key>/out             the result (Range works)
"""

from __future__ import annotations

import json
import re
import secrets
import shutil
import subprocess
import threading
import time
from dataclasses import dataclass, field
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlsplit

TOKEN_HEADER = "X-Tunedeck-Token"  # noqa: S105 - a header name
SEGMENT_S = 600
KEEP_S = 7 * 86400
MAX_CHUNK = 16 << 20
KEY = re.compile(r"^[0-9a-f]{32,64}$")
PLAN_KEYS = ("total", "bitrate", "rate", "channels")
PORT = 8779
# "/encode/<key>" and "/encode/<key>/out", split on "/".
JOB_PARTS, OUT_PARTS = 2, 3
ALL_ADDRESSES = "0.0.0.0"  # noqa: S104 - the phone reaches it over the LAN; every request needs the token


@dataclass
class Encoder:
    """The job store and its encode threads (`workers` at a time)."""

    jobs_dir: Path
    workers: int = 2
    ffmpeg: str = "ffmpeg"
    ffprobe: str = "ffprobe"
    lock: threading.Lock = field(default_factory=threading.Lock)
    active: set[str] = field(default_factory=set)
    slots: threading.Semaphore = field(init=False)

    def __post_init__(self) -> None:
        """Make the store and the worker slots."""
        self.jobs_dir.mkdir(parents=True, exist_ok=True)
        self.slots = threading.Semaphore(self.workers)

    def job(self, key: str) -> Path:
        """Return the job's dir (KeyError on a malformed key)."""
        if not KEY.match(key):
            raise KeyError(key)
        return self.jobs_dir / key

    def meta(self, key: str) -> dict[str, int] | None:
        """Return the job's plan, or None when no upload began."""
        path = self.job(key) / "meta.json"
        return json.loads(path.read_text()) if path.is_file() else None

    def status(self, key: str) -> dict[str, Any]:
        """Return what the phone needs to carry on: bytes the PC holds and the state."""
        job, meta = self.job(key), self.meta(key)
        src = job / "src"
        have = src.stat().st_size if src.is_file() else 0
        if (job / "out.m4a").is_file():
            state = "done"
        elif (job / "error").is_file():
            return {
                "have": have,
                "state": "failed",
                "error": (job / "error").read_text(),
            }
        elif meta is None or have < meta["total"]:
            state = "upload"
        else:
            state = "encoding"
            self.start(key)  # a PC restart left it half done
        return {"have": have, "state": state}

    def append(
        self, key: str, offset: int, plan: dict[str, int], chunk: bytes
    ) -> dict[str, Any]:
        """Append `chunk` at `offset`; a gap or overlap returns the status unchanged."""
        job = self.job(key)
        job.mkdir(exist_ok=True)
        with self.lock:
            if self.meta(key) is None:
                (job / "meta.json").write_text(json.dumps(plan))
            src = job / "src"
            have = src.stat().st_size if src.is_file() else 0
            total = int(self.meta(key)["total"])  # type: ignore[index]
            if offset != have or have + len(chunk) > total:
                return {**self.status(key), "conflict": True}
            with src.open("ab") as fh:
                fh.write(chunk)
        return self.status(key)

    def start(self, key: str) -> None:
        """Run the encode in a thread unless one already runs."""
        with self.lock:
            if key in self.active:
                return
            self.active.add(key)
        threading.Thread(target=self._run, args=(key,), daemon=True).start()

    def _run(self, key: str) -> None:
        job = self.job(key)
        try:
            with self.slots:
                self._encode(job, self.meta(key) or {})
        except (OSError, subprocess.CalledProcessError, ValueError) as exc:
            (job / "error").write_text(f"{type(exc).__name__}: {exc}"[:500])
        finally:
            with self.lock:
                self.active.discard(key)

    def _encode(self, job: Path, plan: dict[str, int]) -> None:
        src = job / "src"
        probe = [
            self.ffprobe,
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "csv=p=0",
        ]
        duration = float(
            subprocess.run(  # noqa: S603 - fixed ffmpeg/ffprobe argv
                [*probe, src], capture_output=True, check=True, text=True
            ).stdout
        )
        count = max(1, -(-int(duration) // SEGMENT_S))
        args = [
            "-ac",
            str(plan["channels"]),
            "-ar",
            str(plan["rate"]),
            "-c:a",
            "libopus",
        ]
        args += [
            "-b:a",
            str(plan["bitrate"]),
            "-vbr",
            "off",
            "-application",
            "voip",
            "-threads",
            "1",
        ]
        for i in range(count):
            seg = job / f"seg-{i}.ogg"
            if seg.is_file():
                continue  # done before a restart
            part = seg.with_suffix(".part")
            cut = ["-ss", str(i * SEGMENT_S), "-t", str(SEGMENT_S)]
            self._ffmpeg(
                [
                    *cut,
                    "-i",
                    str(src),
                    "-vn",
                    "-map",
                    "0:a:0",
                    *args,
                    "-f",
                    "ogg",
                    str(part),
                ]
            )
            part.replace(seg)
        listing = job / "segments.txt"
        listing.write_text("".join(f"file 'seg-{i}.ogg'\n" for i in range(count)))
        part = job / "out.part"
        self._ffmpeg(
            [
                "-f",
                "concat",
                "-safe",
                "0",
                "-i",
                str(listing),
                "-c",
                "copy",
                "-f",
                "mp4",
                str(part),
            ]
        )
        part.replace(job / "out.m4a")

    def _ffmpeg(self, args: list[str]) -> None:
        base = [self.ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-y"]
        subprocess.run(  # noqa: S603 - fixed ffmpeg/ffprobe argv
            [*base, *args], check=True, capture_output=True, timeout=3600
        )

    def sweep(self, now: float | None = None) -> None:
        """Drop jobs nobody touched for KEEP_S (the phone fetched them or gave up)."""
        limit = (now or time.time()) - KEEP_S
        for job in self.jobs_dir.iterdir():
            if (
                job.is_dir()
                and job.name not in self.active
                and job.stat().st_mtime < limit
            ):
                shutil.rmtree(job, ignore_errors=True)


def _check_put(parts: list[str], length: int) -> None:
    """Raise ValueError unless it is a PUT to /encode/<key> of at most MAX_CHUNK."""
    if len(parts) != JOB_PARTS or parts[0] != "encode" or length > MAX_CHUNK:
        raise ValueError(parts)


class EncoderServer(ThreadingHTTPServer):
    """ThreadingHTTPServer carrying the encoder and the token."""

    daemon_threads = True

    def __init__(self, address: tuple[str, int], encoder: Encoder, token: str) -> None:
        """Bind `address`; requests need `token`."""
        super().__init__(address, EncoderHandler)
        self.encoder, self.token = encoder, token


class EncoderHandler(BaseHTTPRequestHandler):
    """The routes in the module docstring."""

    server: EncoderServer

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        """Quiet: the phone polls."""

    def _send(self, code: int, body: dict[str, Any]) -> None:
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _route(self) -> tuple[str, list[str], dict[str, list[str]]] | None:
        sent = self.headers.get(TOKEN_HEADER) or ""
        if not secrets.compare_digest(sent, self.server.token):
            self._send(HTTPStatus.FORBIDDEN, {"error": "token"})
            return None
        url = urlsplit(self.path)
        return url.path, url.path.strip("/").split("/"), parse_qs(url.query)

    def do_GET(self) -> None:
        """Health, a job's status, or its result."""
        if (route := self._route()) is None:
            return
        path, parts, _ = route
        try:
            if path == "/health":
                self._send(HTTPStatus.OK, {"ok": True})
            elif len(parts) == JOB_PARTS and parts[0] == "encode":
                self._send(HTTPStatus.OK, self.server.encoder.status(parts[1]))
            elif len(parts) == OUT_PARTS and parts[0] == "encode" and parts[2] == "out":
                self._file(self.server.encoder.job(parts[1]) / "out.m4a")
            else:
                self._send(HTTPStatus.NOT_FOUND, {"error": "route"})
        except KeyError:
            self._send(HTTPStatus.BAD_REQUEST, {"error": "key"})

    def _file(self, path: Path) -> None:
        if not path.is_file():
            self._send(HTTPStatus.NOT_FOUND, {"error": "not done"})
            return
        size = path.stat().st_size
        start = 0
        if m := re.fullmatch(r"bytes=(\d+)-", self.headers.get("Range") or ""):
            start = min(int(m.group(1)), size)
        self.send_response(HTTPStatus.PARTIAL_CONTENT if start else HTTPStatus.OK)
        self.send_header("Content-Length", str(size - start))
        self.send_header("X-Total-Length", str(size))
        self.end_headers()
        with path.open("rb") as fh:
            fh.seek(start)
            shutil.copyfileobj(fh, self.wfile)

    def do_PUT(self) -> None:
        """Append one upload chunk at ?offset=, with the plan in the query."""
        if (route := self._route()) is None:
            return
        _, parts, query = route
        length = int(self.headers.get("Content-Length") or 0)
        try:
            plan = {k: int(query[k][0]) for k in PLAN_KEYS}
            offset = int(query["offset"][0])
            _check_put(parts, length)
            status = self.server.encoder.append(
                parts[1], offset, plan, self.rfile.read(length)
            )
        except KeyError, ValueError, IndexError:
            self._send(HTTPStatus.BAD_REQUEST, {"error": "request"})
            return
        self._send(
            HTTPStatus.CONFLICT if status.pop("conflict", False) else HTTPStatus.OK,
            status,
        )


def token(state: Path) -> str:
    """Return the shared token in `state/encode_token` (0600), made on first use."""
    path = state / "encode_token"
    if path.is_file() and (text := path.read_text().strip()):
        return text
    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    text = secrets.token_urlsafe(24)
    path.touch(mode=0o600)
    path.write_text(text + "\n")
    return text


def main(argv: list[str]) -> int:
    """`python -m tunedeck_desktop.encoder [port]`: serve until killed."""
    home = Path.home()
    encoder = Encoder(home / ".cache" / "tunedeck-encode")
    encoder.sweep()
    for job in encoder.jobs_dir.iterdir():
        if job.is_dir():
            encoder.status(job.name)  # restart the encodes a PC restart cut off
    port = int(argv[0]) if argv else PORT
    server = EncoderServer(
        (ALL_ADDRESSES, port), encoder, token(home / ".local" / "state" / "tunedeck")
    )
    server.serve_forever()
    return 0


if __name__ == "__main__":
    import sys

    raise SystemExit(main(sys.argv[1:]))
