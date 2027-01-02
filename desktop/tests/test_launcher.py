"""bin/tunedeck end to end, with a fake browser (never touches a display)."""

from __future__ import annotations

import os
import stat
import subprocess
import sys
import time
from pathlib import Path

import pytest

DESKTOP = Path(__file__).resolve().parent.parent
LAUNCHER = DESKTOP / "bin" / "tunedeck"

# Fake browser: logs its argv, fetches the app page and an API call through
# the real server, then optionally leaves a "handoff" process holding the
# profile (like Chrome passing the URL to an already-running instance).
FAKE_BROWSER = r"""#!/bin/bash
set -euo pipefail
printf '%s\n' "$@" > "$FAKE_LOG"
url=""; profile=""
for arg in "$@"; do
    case "$arg" in
        --app=*) url="${arg#--app=}" ;;
        --user-data-dir=*) profile="${arg#--user-data-dir=}" ;;
    esac
done
base="${url%%#*}"; token="${url#*#token=}"
curl -sf "$base" -o "$FAKE_LOG.index"
curl -sf -H "X-Tunedeck-Token: $token" -d '{"method":"capabilities"}' \
    "${base}api/call" -o "$FAKE_LOG.api" || echo "api-failed" > "$FAKE_LOG.api"
if [[ "${FAKE_HANDOFF:-0}" == 1 ]]; then
    (exec -a "fakechrome --user-data-dir=$profile" sleep "${FAKE_HOLD:-2}") &
fi
"""


def _env(tmp_path: Path, **extra: str) -> dict[str, str]:
    web = tmp_path / "web"
    web.mkdir(exist_ok=True)
    (web / "index.html").write_text("<p>hi</p>")
    browser = tmp_path / "fake-browser"
    browser.write_text(FAKE_BROWSER)
    browser.chmod(browser.stat().st_mode | stat.S_IXUSR)
    return {
        # Coverage's subprocess patch rides on COVERAGE_* variables.
        **{k: v for k, v in os.environ.items() if k.startswith("COVERAGE")},
        "PATH": os.environ["PATH"],
        "HOME": str(tmp_path),
        "XDG_STATE_HOME": str(tmp_path / "state"),
        "TUNEDECK_PYTHON": sys.executable,
        "TUNEDECK_WEB_ROOT": str(web),
        "TUNEDECK_BROWSER": str(browser),
        "FAKE_LOG": str(tmp_path / "browser.log"),
        **extra,
    }


def _run(env: dict[str, str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(LAUNCHER)],
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )


def test_launches_app_window_and_stops_server(tmp_path: Path) -> None:
    proc = _run(_env(tmp_path))
    assert proc.returncode == 0, proc.stderr
    args = (tmp_path / "browser.log").read_text().splitlines()
    app = next(a for a in args if a.startswith("--app="))
    assert app.startswith("--app=http://127.0.0.1:")
    assert "/#token=" in app
    state = tmp_path / "state" / "tunedeck"
    assert f"--user-data-dir={state / 'chrome-profile'}" in args
    assert "--class=tunedeck" in args
    assert (tmp_path / "browser.log.index").read_text() == "<p>hi</p>"
    assert '"youtube_available": true' in (tmp_path / "browser.log.api").read_text()
    assert not (state / "url").exists()  # server shut down and cleaned up
    assert not (state / "pid").exists()
    # The real core answered (its capabilities shape, not a fake echo).
    assert (tmp_path / "browser.log.api").read_text() == (
        '{"youtube_available": true, "ytdlp_version": null}'
    )


@pytest.mark.parametrize("nouveau", [True, False])
def test_gpu_is_off_only_on_nouveau(tmp_path: Path, *, nouveau: bool) -> None:
    driver = tmp_path / "nouveau"
    if nouveau:
        driver.mkdir()
    proc = _run(_env(tmp_path, TUNEDECK_NOUVEAU=str(driver)))
    assert proc.returncode == 0, proc.stderr
    args = (tmp_path / "browser.log").read_text().splitlines()
    assert ("--disable-gpu" in args) is nouveau
    assert "" not in args  # no empty argument: Chrome would open it as a page


@pytest.mark.parametrize(
    ("conf", "passed"),
    [
        (
            "--load-extension=/h/.claude/chrome/extension,/x/ublock,/x/leechblock\n",
            ["--load-extension=/x/ublock,/x/leechblock"],
        ),
        ("--load-extension=/h/.claude/chrome/extension", ["--load-extension="]),
        ("# none\n--load-extension=/x/ublock\n", []),
        ("--foo\n", []),
    ],
)
def test_only_claudes_extension_is_left_out(
    tmp_path: Path, conf: str, passed: list[str]
) -> None:
    config = tmp_path / ".config"
    config.mkdir()
    (config / "fake-browser-flags.conf").write_text(conf)
    proc = _run(_env(tmp_path))
    assert proc.returncode == 0, proc.stderr
    args = (tmp_path / "browser.log").read_text().splitlines()
    assert [a for a in args if a.startswith("--load-extension")] == passed
    assert "" not in args


def test_second_launch_reuses_running_server(tmp_path: Path) -> None:
    env_a = _env(tmp_path, FAKE_HANDOFF="1", FAKE_HOLD="4")
    first = subprocess.Popen([str(LAUNCHER)], env=env_a, stderr=subprocess.PIPE)
    state = tmp_path / "state" / "tunedeck"
    log_a = tmp_path / "browser.log"
    for _ in range(100):
        if log_a.exists() and (tmp_path / "browser.log.api").exists():
            break
        time.sleep(0.1)
    env_b = {**env_a, "FAKE_LOG": str(tmp_path / "b.log"), "FAKE_HANDOFF": "0"}
    second = _run(env_b)
    assert second.returncode == 0, second.stderr
    app_a = log_a.read_text().splitlines()[0]
    assert (tmp_path / "b.log").read_text().splitlines()[0] == app_a
    assert '"youtube_available": true' in (tmp_path / "b.log.api").read_text()
    assert (state / "pid").exists()  # B did not stop A's server
    assert first.wait(timeout=20) == 0
    assert not (state / "pid").exists()


def test_waits_for_handed_off_browser(tmp_path: Path) -> None:
    proc = _run(_env(tmp_path, FAKE_HANDOFF="1"))
    assert proc.returncode == 0, proc.stderr
    profile = tmp_path / "state" / "tunedeck" / "chrome-profile"
    still = subprocess.run(
        ["pgrep", "-f", "--", f"--user-data-dir={profile}"],
        capture_output=True,
        check=False,
    )
    assert still.returncode == 1  # launcher outlived the handoff process


def test_missing_venv_python_fails_clearly(tmp_path: Path) -> None:
    proc = _run(_env(tmp_path, TUNEDECK_PYTHON=str(tmp_path / "nope")))
    assert proc.returncode == 1
    assert "install.sh" in proc.stderr


def test_server_that_dies_at_start_is_reported(tmp_path: Path) -> None:
    env = _env(tmp_path)
    (Path(env["TUNEDECK_WEB_ROOT"]) / "index.html").unlink()
    proc = _run(env)
    assert proc.returncode == 1
    assert "server failed to start" in proc.stderr


def test_no_browser_found(tmp_path: Path) -> None:
    tools = tmp_path / "tools"
    tools.mkdir()
    for tool in ("dirname", "readlink"):
        (tools / tool).symlink_to(f"/usr/bin/{tool}")
    env = _env(tmp_path, PATH=str(tools))
    env.pop("TUNEDECK_BROWSER")
    proc = subprocess.run(
        ["/bin/bash", str(LAUNCHER)],
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )
    assert proc.returncode == 1
    assert "TUNEDECK_BROWSER" in proc.stderr


@pytest.mark.skipif(
    subprocess.run(["which", "shellcheck"], capture_output=True, check=False).returncode
    != 0,
    reason="shellcheck not installed",
)
def test_shellcheck_clean() -> None:
    for script in (LAUNCHER, DESKTOP / "install.sh"):
        proc = subprocess.run(
            ["shellcheck", str(script)], capture_output=True, text=True, check=False
        )
        assert proc.returncode == 0, proc.stdout
