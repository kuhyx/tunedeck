"""settings_get / settings_set: defaults ON, partial updates, persisted JSON."""

from __future__ import annotations

import json

from tests.conftest import World
from tunedeck_core import api, sponsorblock

ALL_ON = dict.fromkeys(sponsorblock.CATEGORIES, True)


def test_defaults_are_all_on_and_need_no_youtube(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("settings_get", {}) == {
        "auto_download": True,
        "sponsorblock": True,
        "encoder_url": "",
        "encoder_token": "",
        "sponsor_categories": ALL_ON,
    }


def test_partial_update_persists_across_cores(world: World) -> None:
    world.configure()
    got = api.call("settings_set", {"auto_download": False, "sponsor_categories": {"intro": False}})
    assert got["auto_download"] is False
    assert got["sponsorblock"] is True
    assert got["sponsor_categories"] == ALL_ON | {"intro": False}
    world.configure()
    assert api.call("settings_get", {}) == got
    got = api.call("settings_set", {"sponsorblock": False})
    assert (got["sponsorblock"], got["sponsor_categories"]["intro"]) == (False, False)


def test_bad_updates_are_rejected_and_change_nothing(world: World) -> None:
    world.configure()
    for bad in (
        {"auto_download": "yes"},
        {"sponsorblock": 1},
        {"volume": 3},
        {"sponsor_categories": {"nope": True}},
        {"sponsor_categories": {"intro": "off"}},
        {"sponsor_categories": ["intro"]},
        {"encoder_url": 5},
        {"encoder_url": "192.168.1.43:8779"},
        {"encoder_token": "x" * 501},
    ):
        assert api.call("settings_set", bad)["error"]["code"] == "bad_params", bad
    assert api.call("settings_get", {})["sponsor_categories"] == ALL_ON


def test_hand_edited_garbage_falls_back_to_defaults(world: World) -> None:
    state = world.tmp / "state"
    state.mkdir()
    (state / "settings.json").write_text(
        json.dumps({"auto_download": "x", "sponsor_categories": {"intro": False, "zzz": 1}})
    )
    world.configure()
    got = api.call("settings_get", {})
    assert got["auto_download"] is True
    assert got["sponsor_categories"] == ALL_ON | {"intro": False}
    (state / "settings.json").write_text(json.dumps({"sponsor_categories": 5}))
    assert api.call("settings_get", {})["sponsor_categories"] == ALL_ON
    (state / "settings.json").write_text("{not json")
    assert api.call("settings_get", {})["auto_download"] is True


def test_the_pc_encoder_address_is_kept_trimmed(world: World) -> None:
    world.configure()
    got = api.call(
        "settings_set", {"encoder_url": " http://192.168.1.43:8779 ", "encoder_token": "t0k "}
    )
    assert (got["encoder_url"], got["encoder_token"]) == ("http://192.168.1.43:8779", "t0k")
    assert api.call("settings_set", {"encoder_url": ""})["encoder_url"] == ""
