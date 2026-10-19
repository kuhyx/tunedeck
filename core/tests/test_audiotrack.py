"""Audio-track classifier: xtags parsing, weak hints, the no-AI-dub choice rule."""

from __future__ import annotations

from typing import Any

import pytest

from tunedeck_core import audiotrack as at
from tunedeck_core.xtags import proto_tags, url_tags

GV = "https://rr1.googlevideo.com/videoplayback?itag={itag}&clen={clen}"
# Real shape: acont=<v>:lang=<l>, percent-encoded in the googlevideo query.
ORIGINAL_DE = "&xtags=acont%3Doriginal%3Alang%3Dde-DE"
AI_DUB_EN = "&xtags=acont%3Ddubbed-auto%3Alang%3Den-US"
# url-safe base64 protobuf, padding stripped (YouTube.js FormatXTags).
PROTO_ORIGINAL_DE = "ChEKBWFjb250EghvcmlnaW5hbAoNCgRsYW5nEgVkZS1ERQ"
PROTO_AI_DUB_EN = "ChQKBWFjb250EgtkdWJiZWQtYXV0bwoNCgRsYW5nEgVlbi1VUw"
PROTO_DRC = "CggKA2RyYxIBMQ"  # drc=1, as YouTube sends it


def test_url_tags_query_path_and_absent() -> None:
    url = GV.format(itag=140, clen=1) + ORIGINAL_DE
    assert url_tags(url) == {"acont": "original", "lang": "de-DE"}
    drc = "https://g/videoplayback?xtags=acont%3Doriginal%3Adrc%3D1%3Alang%3Den"
    assert url_tags(drc) == {"acont": "original", "drc": "1", "lang": "en"}
    hls = "https://g/api/manifest/hls_playlist/itag/234/xtags/acont%3Ddubbed-auto%3Alang%3Dfr/x"
    assert url_tags(hls)["acont"] == "dubbed-auto"
    assert url_tags("https://g/videoplayback?itag=140") == {}
    assert url_tags("https://g/videoplayback?xtags=sr%3D1&xtags=junk") == {"sr": "1"}


def test_proto_tags_decodes_real_shapes_and_never_raises() -> None:
    assert proto_tags(PROTO_ORIGINAL_DE) == {"acont": "original", "lang": "de-DE"}
    assert proto_tags(PROTO_AI_DUB_EN)["acont"] == "dubbed-auto"
    assert proto_tags(PROTO_DRC) == {"drc": "1"}
    garbage = ("", "!!!", "CggKA2Ry", "/w", "ChEKBWFjb250Egh", "CAE", "CQAAAAAAAAAA", "Cw", "CQAA")
    for raw in garbage:
        assert proto_tags(raw) == {}
    assert proto_tags("EgA") == {}  # top-level field 2: not an XTag
    assert proto_tags("CgISAA") == {}  # an XTag without a key


def _it(xtags: str | None = None, url_x: str = "", **extra: Any) -> dict[str, Any]:
    fmt: dict[str, Any] = {
        "itag": 140,
        "mimeType": 'audio/mp4; codecs="mp4a.40.2"',
        "url": GV.format(itag=140, clen=10) + url_x,
        "contentLength": "10",
        **extra,
    }
    if xtags is not None:
        fmt["xtags"] = xtags
    return fmt


def test_innertube_track_reads_xtags_audio_track_and_drc() -> None:
    trap = {"displayName": "English (United States) (default)", "id": "en-US.4"}
    track = at.innertube_track(_it(PROTO_AI_DUB_EN, audioTrack={**trap, "audioIsDefault": True}))
    assert (track.acont, track.lang, track.track_id, track.default) == (
        "dubbed-auto",
        "en-US",
        "en-US.4",
        True,
    )
    assert (track.itag, track.filesize, track.drc, track.multi) == (140, 10, False, True)
    assert at.innertube_track(_it(url_x=ORIGINAL_DE)).acont == "original"
    assert at.innertube_track(_it(PROTO_DRC, isDrc=False)).drc
    assert at.innertube_track(_it(isDrc=True)).drc
    hint = at.innertube_track(_it(audioTrack={"displayName": "German original", "id": "de.3"}))
    assert (hint.acont, hint.lang) == ("original", "de")
    plain = at.innertube_track(_it(itag="x", contentLength="?"))
    assert (plain.acont, plain.itag, plain.filesize, plain.multi) == (None, None, None, False)


def _yt(format_id: str, url_x: str = "", **extra: Any) -> dict[str, Any]:
    itag = format_id.split("-", maxsplit=1)[0]
    return {
        "format_id": format_id,
        "url": GV.format(itag=itag, clen=7) + url_x,
        "ext": "m4a",
        "vcodec": "none",
        "acodec": "mp4a.40.2",
        "protocol": "https",
        **extra,
    }


@pytest.mark.parametrize(
    ("fmt", "acont"),
    [
        (_yt("140-0", AI_DUB_EN, language_preference=10), "dubbed-auto"),  # xtags win
        (_yt("234", format_note="English dubbed-auto", language="en"), "dubbed-auto"),
        (_yt("140-1", format_note="German (Germany) original, medium"), "original"),
        (_yt("140-2", language_preference=10, language="de"), "original"),
        (_yt("140-3", language_preference=-10, language="en-desc"), "descriptive"),
        (_yt("140-4", format_note="English descriptive, medium"), "descriptive"),
        (_yt("140-5", format_note="English (United States) (default), medium"), None),
        (_yt("140-6", language_preference=5, language="en-US"), None),
        (_yt("140-7", format_note="French dubbed, medium"), "dubbed"),
        (_yt("140-8", format_note="French secondary, medium"), "secondary"),
    ],
)
def test_ytdlp_track_hints_and_the_default_trap(fmt: dict[str, Any], acont: str | None) -> None:
    assert at.ytdlp_track(fmt).acont == acont


def test_ytdlp_track_fields() -> None:
    track = at.ytdlp_track(_yt("140-drc", ORIGINAL_DE, language="de-DE", filesize=99))
    assert (track.itag, track.lang, track.drc, track.filesize, track.track_id) == (
        140,
        "de-DE",
        True,
        99,
        None,
    )
    bare = at.ytdlp_track({"format_id": "251", "format_note": "medium, DRC", "url": "u"})
    assert (bare.itag, bare.drc, bare.filesize, bare.multi) == (251, True, None, False)
    assert at.ytdlp_track({"format_id": "hls-x"}).itag is None


def _pick(*tracks: at.Track) -> at.Track | None:
    choice = at.choose([(t, t) for t in tracks], lambda _i, _f: ())
    return None if choice is None else choice.track


def _t(itag: int, acont: str | None, **kw: Any) -> at.Track:
    fields: dict[str, Any] = {"lang": None, "track_id": None, "default": False, "drc": False}
    fields["multi"] = acont is not None
    fields.update(kw)
    return at.Track(itag=itag, acont=acont, filesize=None, **fields)


def test_choose_rule() -> None:
    dub = _t(1, "dubbed-auto", default=True, lang="en-US")
    orig = _t(2, "original", lang="de-DE")
    orig_drc = _t(3, "original", drc=True)
    assert _pick(dub, orig) == orig  # default is not safe
    assert _pick(orig_drc, dub) == orig_drc
    assert _pick(orig_drc, orig) == orig  # non-drc first
    assert _pick(_t(4, "descriptive"), dub, orig) == orig
    human = _t(5, "dubbed")
    assert _pick(dub, human, _t(6, "descriptive")) == human
    secondary = _t(7, "secondary")
    assert _pick(dub, secondary) == secondary
    single = _t(8, None)
    assert _pick(single) == single  # single-track video
    hidden = _t(9, None, multi=True)
    assert _pick(hidden, human) == human  # unknown on a multi-track video ranks last
    assert _pick(hidden, dub) == hidden
    descriptive = _t(10, "descriptive")
    assert _pick(descriptive, dub) == descriptive
    assert _pick() is None


def test_quality_breaks_ties_within_a_class() -> None:
    low, high = _t(1, "original"), _t(2, "original")
    choice = at.choose([(low, low), (high, high)], lambda i, _f: (i,))
    assert choice is not None
    assert choice.track == high


def test_choice_event_and_local_fields() -> None:
    dub = _t(140, "dubbed-auto", lang="en-US", track_id="en-US.4", default=True)
    choice = at.choose([({"x": 1}, dub)], lambda _i, _f: ())
    assert choice is not None
    assert (choice.fmt, choice.ai_dub, choice.banned) == ({"x": 1}, True, True)
    entry = {
        "itag": 140,
        "acont": "dubbed-auto",
        "lang": "en-US",
        "track_id": "en-US.4",
        "default": True,
        "drc": False,
        "filesize": None,
    }
    assert choice.event() == {"chosen": entry, "offered": [entry], "ai_dub": True}
    assert choice.local_fields() == {
        "itag": 140,
        "audio_track_id": "en-US.4",
        "acont": "dubbed-auto",
        "filesize": None,
        "ai_dub": True,
    }
    desc = _t(1, "descriptive")
    only_desc = at.choose([(desc, desc)], lambda _i, _f: ())
    assert only_desc is not None
    assert (only_desc.banned, only_desc.ai_dub) == (True, False)
    assert at.no_track_event() == {"chosen": None, "offered": [], "ai_dub": False}
