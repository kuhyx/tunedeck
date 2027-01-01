"""Entry point: `python -m tunedeck_desktop --web-root DIR [--media-root DIR]`."""

from __future__ import annotations

import argparse
import os
import secrets
import signal
import sys
from collections.abc import Callable, Mapping, Sequence
from pathlib import Path
from typing import TYPE_CHECKING

from tunedeck_desktop import statefile
from tunedeck_desktop.core_bridge import CoreCall, load_core_call
from tunedeck_desktop.login import with_login
from tunedeck_desktop.server import LOOPBACK, AppConfig, TunedeckServer, bind

if TYPE_CHECKING:
    from types import FrameType

CoreLoader = Callable[[Path, Path], CoreCall]
Serve = Callable[[TunedeckServer], None]


def _serve_forever(server: TunedeckServer) -> None:
    server.serve_forever()


def on_sigterm(_signum: int, _frame: FrameType | None) -> None:
    """Turn SIGTERM (launcher closing) into a normal exit so cleanup runs."""
    raise SystemExit(0)


def _parse(argv: Sequence[str], home: Path) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="tunedeck_desktop")
    parser.add_argument("--web-root", type=Path, required=True)
    parser.add_argument(
        "--media-root", type=Path, default=home / "data" / "music" / "tunedeck"
    )
    return parser.parse_args(argv)


def main(
    argv: Sequence[str],
    *,
    env: Mapping[str, str] = os.environ,
    core_loader: CoreLoader = load_core_call,
    serve: Serve = _serve_forever,
) -> int:
    """Run the wrapper until SIGTERM; returns the process exit code."""
    args = _parse(argv, Path(env["HOME"]))
    if not (args.web_root / "index.html").is_file():
        print(f"tunedeck: no index.html in {args.web_root}", file=sys.stderr)  # noqa: T201
        return 2
    args.media_root.mkdir(parents=True, exist_ok=True)
    state = statefile.state_dir(env)
    token = secrets.token_urlsafe(32)
    core_call = with_login(
        core_loader(state, args.media_root),
        state / "chrome-profile",
        env.get("TUNEDECK_BROWSER"),
    )
    config = AppConfig(args.web_root, args.media_root, token, core_call)
    server = bind(config, statefile.read_last_port(state))
    port = int(server.server_address[1])
    signal.signal(signal.SIGTERM, on_sigterm)
    statefile.write_running(
        state, f"http://{LOOPBACK}:{port}/#token={token}", port, os.getpid()
    )
    try:
        serve(server)
    finally:
        statefile.clear_running(state)
        server.server_close()
    return 0
