"""Shared fakes: no test touches the real network or real yt-dlp."""

from __future__ import annotations

import types
from collections.abc import Callable, Iterator, Mapping
from dataclasses import dataclass, field
from http.cookiejar import CookieJar
from pathlib import Path
from typing import Any

import pytest
from hypothesis import settings
from hypothesis.configuration import set_hypothesis_home_dir

from tunedeck_core import api, oembed, original_title
from tunedeck_core.core import Deps
from tunedeck_core.errors import NetworkError

# Deterministic properties, and no .hypothesis/ example DB dropped in the cwd.
set_hypothesis_home_dir(Path(__file__).resolve().parents[1] / ".hypothesis")
settings.register_profile("tunedeck", derandomize=True, database=None)
settings.load_profile("tunedeck")

FIXTURES = Path(__file__).parent / "fixtures"
COOKIE = "SID=abc; __Secure-3PAPISID=sapi/sid-1; HSID=x"


class FakeYtdlpError(Exception):
    """Stands in for yt_dlp.utils.YoutubeDLError."""


Extractor = Callable[["FakeYDL", str, bool], dict[str, Any]]


@dataclass
class YdlState:
    """Records every FakeYDL built and answers extract_info calls."""

    extractor: Extractor | None = None
    instances: list[FakeYDL] = field(default_factory=list)
    calls: list[tuple[str, bool]] = field(default_factory=list)


class FakeYDL:
    """Minimal YoutubeDL lookalike driven by a YdlState."""

    state: YdlState = YdlState()

    def __init__(self, params: dict[str, Any]) -> None:
        self.params = params
        self.cookiejar = CookieJar()
        self.state.instances.append(self)

    def __enter__(self) -> FakeYDL:
        return self

    def __exit__(self, *exc: object) -> None:
        return None

    def extract_info(self, url: str, *, download: bool = False) -> dict[str, Any]:
        self.state.calls.append((url, download))
        assert self.state.extractor is not None
        return _select(self.params.get("format"), self.state.extractor(self, url, download))


def _select(fmt: Any, info: dict[str, Any]) -> dict[str, Any]:
    """Like yt-dlp: a callable `format` picks from `formats`; the pick is merged in."""
    if not callable(fmt) or "formats" not in info:
        return info
    chosen = list(fmt({"formats": info["formats"]}))
    if not chosen:
        msg = "Requested format is not available"
        raise FakeYtdlpError(msg)
    return {**info, **chosen[0]}


def make_fake_module(state: YdlState, version: str = "2026.10.15.1") -> types.ModuleType:
    """Build a module object shaped like the parts of yt_dlp the core uses."""
    module = types.ModuleType("yt_dlp")
    ydl_cls = type("YoutubeDL", (FakeYDL,), {"state": state})
    module.YoutubeDL = ydl_cls  # type: ignore[attr-defined]
    module.utils = types.SimpleNamespace(YoutubeDLError=FakeYtdlpError)  # type: ignore[attr-defined]
    module.version = types.SimpleNamespace(__version__=version)  # type: ignore[attr-defined]
    return module


@dataclass
class FakeHttp:
    """Routes URLs to canned bytes; records requests; can raise per URL."""

    routes: dict[str, bytes | Exception] = field(default_factory=dict)
    requests: list[tuple[str, dict[str, str] | None]] = field(default_factory=list)
    # InnerTube POSTs: an unrouted URL fails like an offline host, so tests
    # that do not care fall straight through to the (fake) yt-dlp.
    post_routes: dict[str, Any] = field(default_factory=dict)
    statuses: dict[str, int | None] = field(default_factory=dict)
    posts: list[tuple[str, dict[str, Any], dict[str, str]]] = field(default_factory=list)

    def get(self, url: str, params: Mapping[str, str] | None = None) -> bytes:
        self.requests.append((url, dict(params) if params is not None else None))
        if url not in self.routes:
            msg = f"unrouted {url}"
            raise NetworkError(msg)
        body = self.routes[url]
        if isinstance(body, Exception):
            raise body
        return body

    def post(
        self, url: str, body: Mapping[str, Any], headers: Mapping[str, str]
    ) -> Mapping[str, Any]:
        self.posts.append((url, dict(body), dict(headers)))
        answer = self.post_routes.get(url)
        if answer is None:
            msg = f"unrouted POST {url}"
            raise NetworkError(msg)
        if isinstance(answer, Exception):
            raise answer
        result: Mapping[str, Any] = answer(body, headers) if callable(answer) else answer
        return result

    def download(self, url: str, dest: Path, progress: Callable[[float], None]) -> None:
        dest.write_bytes(self.get(url))
        progress(1.0)


class FakeYTMusic:
    """Duck-typed YTMusic; each method returns what the test stored in `answers`."""

    def __init__(self, answers: dict[str, Any]) -> None:
        self.answers = answers
        self.calls: list[tuple[str, tuple[Any, ...], dict[str, Any]]] = []

    def __getattr__(self, name: str) -> Callable[..., Any]:
        def method(*args: Any, **kwargs: Any) -> Any:
            self.calls.append((name, args, kwargs))
            value = self.answers[name]
            if isinstance(value, Exception):
                raise value
            return value(*args, **kwargs) if callable(value) else value

        return method


@dataclass
class World:
    """Everything a test can poke: fakes plus the factory call log."""

    tmp: Path
    http: FakeHttp
    ydl: YdlState
    ytm: FakeYTMusic
    ytm_factory_calls: list[str | None] = field(default_factory=list)
    latency: list[dict[str, Any]] = field(default_factory=list)
    load_calls: list[str | None] = field(default_factory=list)
    # How often the core told the host that files on disk changed (MediaStore re-sync).
    files_changed: int = 0
    # delete_local's host hook: each call's paths, the shared-copy size per
    # path it reports freed, and an error to raise instead.
    exports_deleted: list[list[str]] = field(default_factory=list)
    export_bytes: dict[str, int] = field(default_factory=dict)
    export_error: Exception | None = None
    # The host's shrink hook (shrink.py); None = a host that cannot re-encode.
    shrink: Callable[[str, str, int, int, int], bool] | None = None

    def deps(self) -> Deps:
        def load(path: str | None) -> types.ModuleType:
            self.load_calls.append(path)
            return make_fake_module(self.ydl)

        def ytm_factory(cookie: str | None, authuser: str) -> Any:
            del authuser
            self.ytm_factory_calls.append(cookie)
            return self.ytm

        return Deps(
            http_get=self.http.get,
            http_download=self.http.download,
            http_post_json=self.http.post,
            http_status=lambda url, _headers: self.http.statuses.get(url, 206),
            latency_sink=self.latency.append,
            load_ytdlp=load,
            ytmusic_factory=ytm_factory,
            spawn=lambda fn: fn(),
            lookup_spawn=lambda fn: fn(),
            files_changed=self._files_changed,
            delete_exports=self._delete_exports,
            shrink=self.shrink,
        )

    def _files_changed(self) -> None:
        self.files_changed += 1

    def _delete_exports(self, paths: list[str]) -> int:
        self.exports_deleted.append(list(paths))
        if self.export_error is not None:
            raise self.export_error
        return sum(self.export_bytes.get(path, 0) for path in paths)

    def configure(self, **overrides: Any) -> None:
        config: dict[str, Any] = {
            "state_dir": str(self.tmp / "state"),
            "downloads_dir": str(self.tmp / "music"),
            "youtube_available": True,
            "ytdlp_path": None,
            "cookies": COOKIE,
        }
        config.update(overrides)
        api.configure(config, deps=self.deps())


@pytest.fixture
def world(tmp_path: Path) -> Iterator[World]:
    w = World(tmp=tmp_path, http=FakeHttp(), ydl=YdlState(), ytm=FakeYTMusic({}))
    yield w
    api.reset()


@pytest.fixture(autouse=True)
def _title_fallback_off(request: pytest.FixtureRequest, monkeypatch: pytest.MonkeyPatch) -> None:
    """Most tests never route oEmbed; keep its yt-dlp fallback from adding yt-dlp calls.

    Tests of the fallback opt in with `@pytest.mark.title_fallback`.
    """
    if request.node.get_closest_marker("title_fallback"):
        return

    def refuse(_core: object, video_id: str, _earlier: str) -> oembed.Original:
        raise oembed.OriginalMissing(video_id)

    monkeypatch.setattr(original_title, "_ytdlp_lang", refuse)
