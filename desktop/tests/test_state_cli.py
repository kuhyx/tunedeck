"""State dir, state files, port reuse and the CLI entry point."""

from __future__ import annotations

import signal
import socket
import stat
import threading
from typing import TYPE_CHECKING, Any

import pytest
from conftest import INDEX_HTML
from http_util import request

from tunedeck_desktop import cli, statefile

if TYPE_CHECKING:
    from pathlib import Path

    from tunedeck_desktop.server import TunedeckServer


def _mode(path: Path) -> int:
    return stat.S_IMODE(path.stat().st_mode)


def test_state_dir_is_private_and_xdg(tmp_path: Path) -> None:
    (tmp_path / "xdg").mkdir(mode=0o755)
    pre = tmp_path / "xdg" / "tunedeck"
    pre.mkdir(mode=0o755)  # pre-existing with loose mode gets tightened
    got = statefile.state_dir({"XDG_STATE_HOME": str(tmp_path / "xdg")})
    assert got == pre
    assert _mode(got) == 0o700


def test_state_dir_falls_back_to_home(tmp_path: Path) -> None:
    got = statefile.state_dir({"HOME": str(tmp_path)})
    assert got == tmp_path / ".local" / "state" / "tunedeck"
    assert _mode(got) == 0o700


def test_running_files_are_0600_and_cleared(tmp_path: Path) -> None:
    statefile.write_running(tmp_path, "http://127.0.0.1:5/#token=t", 5, 42)
    for name in ("url", "pid", "port"):
        assert _mode(tmp_path / name) == 0o600, name
    assert (tmp_path / "url").read_text() == "http://127.0.0.1:5/#token=t"
    assert (tmp_path / "pid").read_text() == "42"
    assert statefile.read_last_port(tmp_path) == 5
    statefile.clear_running(tmp_path)
    assert not (tmp_path / "url").exists()
    assert not (tmp_path / "pid").exists()
    assert statefile.read_last_port(tmp_path) == 5  # survives for reuse
    statefile.clear_running(tmp_path)  # idempotent


@pytest.mark.parametrize("text", ["", "abc", "0", "70000"])
def test_read_last_port_rejects_garbage(tmp_path: Path, text: str) -> None:
    (tmp_path / "port").write_text(text)
    assert statefile.read_last_port(tmp_path) is None


def test_read_last_port_missing(tmp_path: Path) -> None:
    assert statefile.read_last_port(tmp_path) is None


def _free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def _run_main(
    tmp_path: Path, web_root: Path, serve: cli.Serve, extra: list[str] | None = None
) -> int:
    env = {"XDG_STATE_HOME": str(tmp_path / "state"), "HOME": str(tmp_path)}
    argv = ["--web-root", str(web_root), *(extra or [])]
    return cli.main(
        argv, env=env, core_loader=lambda _state, _media: _echo, serve=serve
    )


def _echo(method: str, params: dict[str, Any]) -> dict[str, Any]:
    return {"method": method, **params}


def test_main_serves_reuses_port_and_cleans_up(tmp_path: Path, web_root: Path) -> None:
    state = tmp_path / "state" / "tunedeck"
    seen: list[tuple[int, str]] = []

    def serve(server: TunedeckServer) -> None:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            check(server)
        finally:
            server.shutdown()
            thread.join(timeout=5)

    def check(server: TunedeckServer) -> None:
        port = int(server.server_address[1])
        url = (state / "url").read_text()
        token = url.split("#token=", 1)[1]
        assert url == f"http://127.0.0.1:{port}/#token={token}"
        assert server.server_address[0] == "127.0.0.1"
        assert request(port, "GET", "/").body == INDEX_HTML
        reply = request(
            port,
            "POST",
            "/api/call",
            headers={"X-Tunedeck-Token": token},
            body=b'{"method": "m", "params": {"k": 1}}',
        )
        assert reply.json() == {"method": "m", "k": 1}
        seen.append((port, token))

    assert _run_main(tmp_path, web_root, serve) == 0
    assert _run_main(tmp_path, web_root, serve) == 0
    (first_port, first_token), (second_port, second_token) = seen
    assert first_port == second_port  # same origin => same IndexedDB
    assert first_token != second_token  # fresh token per launch
    assert not (state / "url").exists()
    assert (tmp_path / "data" / "music" / "tunedeck").is_dir()  # default media root


def test_main_falls_back_when_port_taken(tmp_path: Path, web_root: Path) -> None:
    taken = _free_port()
    state = tmp_path / "state" / "tunedeck"
    state.mkdir(parents=True)
    (state / "port").write_text(str(taken))
    ports: list[int] = []
    with socket.socket() as blocker:
        blocker.bind(("127.0.0.1", taken))
        blocker.listen()
        rc = _run_main(
            tmp_path,
            web_root,
            lambda s: ports.append(int(s.server_address[1])),
            ["--media-root", str(tmp_path / "m")],
        )
    assert rc == 0
    assert ports
    assert ports[0] != taken
    assert statefile.read_last_port(state) == ports[0]


def test_main_rejects_web_root_without_index(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    assert _run_main(tmp_path, tmp_path / "empty", lambda _s: None) == 2
    assert "index.html" in capsys.readouterr().err


def test_main_cleans_up_when_serve_raises(tmp_path: Path, web_root: Path) -> None:
    def boom(_server: TunedeckServer) -> None:
        raise SystemExit(0)

    with pytest.raises(SystemExit):
        _run_main(tmp_path, web_root, boom)
    assert not (tmp_path / "state" / "tunedeck" / "url").exists()


def test_sigterm_handler_exits() -> None:
    with pytest.raises(SystemExit):
        cli.on_sigterm(signal.SIGTERM, None)


def test_main_installs_sigterm_handler(tmp_path: Path, web_root: Path) -> None:
    previous = signal.getsignal(signal.SIGTERM)
    try:
        installed: list[object] = []
        _run_main(
            tmp_path,
            web_root,
            lambda _s: installed.append(signal.getsignal(signal.SIGTERM)),
        )
        assert installed == [cli.on_sigterm]
    finally:
        signal.signal(signal.SIGTERM, previous)
