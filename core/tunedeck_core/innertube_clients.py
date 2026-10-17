"""InnerTube client identities: yt-dlp master's definition once loaded, else a pinned copy."""

from __future__ import annotations

import sys
from collections.abc import Mapping
from dataclasses import dataclass
from typing import Any

YTDLP_CLIENTS_MODULE = "yt_dlp.extractor.youtube._base"


@dataclass(frozen=True)
class Client:
    """One InnerTube client identity: context.client plus its numeric id."""

    name: str
    client_id: int
    context: Mapping[str, Any]

    @property
    def user_agent(self) -> str:
        """The UA both the API and googlevideo expect for this client."""
        return str(self.context.get("userAgent", ""))


# Pinned copies of yt-dlp master's JS-less clients that need no PO token here:
# `visionos` (its own default) and `android_vr`. Used until yt-dlp has been
# imported; then master's values win.
PINNED: Mapping[str, Client] = {
    "visionos": Client(
        "visionos",
        101,
        {
            "clientName": "VISIONOS",
            "clientVersion": "1.02",
            "deviceMake": "Apple",
            "deviceModel": "RealityDevice17,1",
            "userAgent": (
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
                "(KHTML, like Gecko) Version/26.0 Safari/605.1.15"
            ),
            "osName": "visionOS",
            "osVersion": "26.5.23O471",
        },
    ),
    "android_vr": Client(
        "android_vr",
        28,
        {
            "clientName": "ANDROID_VR",
            "clientVersion": "1.65.10",
            "deviceMake": "Oculus",
            "deviceModel": "Quest 3",
            "androidSdkVersion": 32,
            "userAgent": (
                "com.google.android.apps.youtube.vr.oculus/1.65.10 "
                "(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
            ),
            "osName": "Android",
            "osVersion": "12L",
        },
    ),
}
DEFAULT_CLIENTS = ("visionos", "android_vr")


def client_for(name: str) -> Client:
    """Master's definition when yt-dlp's youtube extractor is loaded, else the pin."""
    base = sys.modules.get(YTDLP_CLIENTS_MODULE)
    table = getattr(base, "INNERTUBE_CLIENTS", {})
    cfg: Any = table.get(name)
    try:
        ctx = dict(cfg["INNERTUBE_CONTEXT"]["client"])
        return Client(name, int(cfg["INNERTUBE_CONTEXT_CLIENT_NAME"]), ctx)
    except KeyError, TypeError, ValueError:
        return PINNED[name]
