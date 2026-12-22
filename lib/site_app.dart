/// Whether this is the public browser build at kuhy.duckdns.org/apps/tunedeck/.
///
/// That build has no backend: the visitor's audio files, playlists and lyrics
/// stay in their own browser. Set by `scripts/build_site_app.sh`.
library;

/// True only in the public browser build.
const bool siteApp = bool.fromEnvironment('SITE_APP');
