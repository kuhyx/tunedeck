"""tunedeck shared core: one JSON dispatch (`api.call`) over yt-dlp, ytmusicapi and RSS.

Host-agnostic: runs inside Chaquopy on Android and inside the desktop HTTP
wrapper. Hosts pass every path and flag in via `api.configure`.
"""

__version__ = "0.1.0"
