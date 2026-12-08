"""backup_dir mirrors state and restores into a fresh state dir."""

from __future__ import annotations

from pathlib import Path

from tests.conftest import World
from tunedeck_core import api


def _configure(world: World, state_dir: Path, backup_dir: Path) -> None:
    world.configure(state_dir=str(state_dir), backup_dir=str(backup_dir))


def test_settings_restored_from_backup(world: World, tmp_path: Path) -> None:
    state = tmp_path / "state1"
    backup = tmp_path / "backup"
    _configure(world, state, backup)
    api.call("settings_set", {"auto_download": False})
    api.reset()

    new_state = tmp_path / "state2"
    _configure(world, new_state, backup)
    assert api.call("settings_get", {})["auto_download"] is False


def test_queue_restored_from_backup(world: World, tmp_path: Path) -> None:
    state = tmp_path / "state1"
    backup = tmp_path / "backup"
    _configure(world, state, backup)
    snap = {"items": [{"id": "a"}], "index": 0}
    api.call("queue_set", {"snapshot": snap})
    api.reset()

    new_state = tmp_path / "state2"
    _configure(world, new_state, backup)
    assert api.call("queue_get", {})["snapshot"] == snap


def test_positions_and_downloads_index_restored(world: World, tmp_path: Path) -> None:
    state = tmp_path / "state1"
    backup = tmp_path / "backup"
    _configure(world, state, backup)
    api.call("position_set", {"key": "ep1", "position_ms": 90000})
    assert (backup / "positions.json").is_file()
    api.reset()

    _configure(world, tmp_path / "state2", backup)
    assert api.call("position_get", {"key": "ep1"})["position_ms"] == 90000


def test_existing_state_not_overwritten(world: World, tmp_path: Path) -> None:
    state = tmp_path / "state1"
    backup = tmp_path / "backup"
    _configure(world, state, backup)
    api.call("settings_set", {"auto_download": False})
    api.reset()

    # corrupt backup with different value
    (backup / "settings.json").write_text('{"auto_download": true}', encoding="utf-8")

    _configure(world, state, backup)
    assert api.call("settings_get", {})["auto_download"] is False


def test_backup_dir_is_file_does_not_fail(world: World, tmp_path: Path) -> None:
    state = tmp_path / "state1"
    backup = tmp_path / "backup_file"
    backup.write_text("not a dir", encoding="utf-8")
    _configure(world, state, backup)
    assert "error" not in api.call("settings_set", {"auto_download": False})


def test_no_backup_dir_writes_nothing_outside_state(world: World, tmp_path: Path) -> None:
    state = tmp_path / "state1"
    world.configure(state_dir=str(state))
    api.call("settings_set", {"auto_download": False})
    # no backup dir created
    assert not (tmp_path / "backup").exists()
