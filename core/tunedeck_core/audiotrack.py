"""Which audio track of a video to play or download: the original, never an AI dub.

Every YouTube audio format carries an audio-content tag `acont` in its xtags
(see `xtags`): `original`, `dubbed` (human), `dubbed-auto` (AI voice-over),
`descriptive`, `secondary`. The `audioTrack.audioIsDefault` flag is no help:
with hl=en the AI English dub is often the default and its displayName reads
"English (United States) (default)". yt-dlp ranks only by displayName
(original > default > other > descriptive) and has no dubbed-auto ban.

Rule (one classifier for the InnerTube and yt-dlp paths): `original`
(non-drc first) > untagged format of a single-track video > human
`dubbed`/`secondary` > untagged format of a multi-track video >
`descriptive` > `dubbed-auto`. The last two are *banned*: they are only
chosen when nothing else is offered, and the caller then tries elsewhere.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from typing import Any
from urllib.parse import parse_qs, urlparse

from tunedeck_core.xtags import proto_tags, url_tags

ORIGINAL = "original"
DUBBED_AUTO = "dubbed-auto"
DESCRIPTIVE = "descriptive"
BANNED = frozenset({DESCRIPTIVE, DUBBED_AUTO})
# Order matters: banned values first, so "dubbed-auto" is never read as "dubbed".
NOTE_HINTS = (DUBBED_AUTO, DESCRIPTIVE, ORIGINAL, "secondary", "dubbed")
# yt-dlp language_preference: 10 = displayName says original, -10 = descriptive;
# 5 (default) carries no information about the content (the AI-dub trap).
PREFERENCE_HINTS = {10: ORIGINAL, -10: DESCRIPTIVE}
AUDIO_TRACK = "audio_track"  # StreamInfo key the extractors hand to extract_audio
LOCAL_FIELDS = ("itag", "audio_track_id", "acont", "filesize", "ai_dub")

JsonDict = dict[str, Any]
Quality = Callable[[int, Any], tuple[Any, ...]]


@dataclass(frozen=True)
class Track:
    """What one format is, as far as its tags and hints tell."""

    itag: int | None
    acont: str | None
    lang: str | None
    track_id: str | None
    default: bool
    drc: bool
    multi: bool  # belongs to an audioTrack, i.e. a multi-track video
    filesize: int | None

    def summary(self) -> JsonDict:
        """Describe the track as an `offered`/`chosen` entry of the audio_track event."""
        return {
            "itag": self.itag,
            "acont": self.acont,
            "lang": self.lang,
            "track_id": self.track_id,
            "default": self.default,
            "drc": self.drc,
            "filesize": self.filesize,
        }


@dataclass(frozen=True)
class Choice:
    """The chosen format, its track and every track it was chosen from."""

    fmt: Any
    track: Track
    offered: tuple[Track, ...]

    @property
    def banned(self) -> bool:
        """Only banned tracks were offered (the caller should look elsewhere)."""
        return self.track.acont in BANNED

    @property
    def ai_dub(self) -> bool:
        """The chosen track is an AI voice-over."""
        return self.track.acont == DUBBED_AUTO

    def event(self) -> JsonDict:
        """`chosen`, `offered` and `ai_dub` fields of the audio_track event."""
        return {
            "chosen": self.track.summary(),
            "offered": [t.summary() for t in self.offered],
            "ai_dub": self.ai_dub,
        }

    def local_fields(self) -> JsonDict:
        """Return the LocalTrack fields recording which track a download saved."""
        return {
            "itag": self.track.itag,
            "audio_track_id": self.track.track_id,
            "acont": self.track.acont,
            "filesize": self.track.filesize,
            "ai_dub": self.ai_dub,
        }


def no_track_event() -> JsonDict:
    """audio_track event fields when nothing was classified (live HLS)."""
    return {"chosen": None, "offered": [], "ai_dub": False}


def _int(raw: object) -> int | None:
    text = str(raw) if raw is not None else ""
    return int(text) if text.isdigit() else None


def _hint(text: str) -> str | None:
    lowered = text.lower()
    return next((value for value in NOTE_HINTS if value in lowered), None)


def innertube_track(fmt: Mapping[str, Any]) -> Track:
    """Classify a raw InnerTube `adaptiveFormats` entry."""
    url = str(fmt.get("url") or "")
    raw = fmt.get("xtags")
    tags = url_tags(url) | (proto_tags(raw) if isinstance(raw, str) else {})
    audio = fmt.get("audioTrack") or {}
    track_id = audio.get("id")
    acont = tags.get("acont")
    if acont is None and audio:
        # displayName is a weak hint: it says "original", never "dubbed-auto".
        acont = _hint(str(audio.get("displayName") or ""))
        acont = acont if acont in {ORIGINAL, DESCRIPTIVE} else None
    lang = tags.get("lang") or (str(track_id).split(".")[0] if track_id else None)
    return Track(
        itag=_int(fmt.get("itag")),
        acont=acont,
        lang=lang,
        track_id=str(track_id) if track_id else None,
        default=bool(audio.get("audioIsDefault")),
        drc=bool(fmt.get("isDrc")) or tags.get("drc") == "1",
        multi=bool(audio),
        filesize=_int(fmt.get("contentLength")),
    )


def ytdlp_track(fmt: Mapping[str, Any]) -> Track:
    """Classify a yt-dlp format dict (it keeps no audioTrack.id, only `language`)."""
    url = str(fmt.get("url") or "")
    tags = url_tags(url)
    note = str(fmt.get("format_note") or "")
    preference = fmt.get("language_preference")
    hinted = PREFERENCE_HINTS.get(preference) if isinstance(preference, int) else None
    acont = tags.get("acont") or _hint(note) or hinted
    format_id = str(fmt.get("format_id") or "")
    query = {k: v[0] for k, v in parse_qs(urlparse(url).query).items()}
    itag = _int(query.get("itag")) or _int(format_id.split("-", maxsplit=1)[0])
    clen = _int(query.get("clen"))
    language = fmt.get("language")
    return Track(
        itag=itag,
        acont=acont,
        lang=tags.get("lang") or (str(language) if language else None),
        track_id=None,
        default=preference == 5 or "(default)" in note,  # noqa: PLR2004 - yt-dlp's default
        drc="drc" in format_id.lower() or "DRC" in note or tags.get("drc") == "1",
        multi=bool(language),
        filesize=_int(fmt.get("filesize")) or clen,
    )


def _tier(track: Track, *, multi_video: bool) -> int:
    """0 is best. Untagged formats are only safe when the whole video is single-track."""
    if track.acont == ORIGINAL:
        return 0
    if track.acont is None:
        return 3 if multi_video else 1
    if track.acont == DESCRIPTIVE:
        return 4
    if track.acont == DUBBED_AUTO:
        return 5
    return 2  # human dubbed, secondary, or a value YouTube adds later


def choose(candidates: Sequence[tuple[Any, Track]], quality: Quality) -> Choice | None:
    """Best (format, track) by class, then non-drc, then `quality(index, format)`."""
    if not candidates:
        return None
    offered = tuple(track for _, track in candidates)
    multi_video = any(t.acont is not None or t.multi for t in offered)

    def key(item: tuple[int, tuple[Any, Track]]) -> tuple[Any, ...]:
        index, (fmt, track) = item
        return (-_tier(track, multi_video=multi_video), not track.drc, *quality(index, fmt))

    _, (fmt, track) = max(enumerate(candidates), key=key)
    return Choice(fmt=fmt, track=track, offered=offered)
