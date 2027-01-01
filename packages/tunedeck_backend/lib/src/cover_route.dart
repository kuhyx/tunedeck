/// Where a cover image is loaded from on this host.
library;

/// Turns a cover's address into the one this host can load; the address
/// itself everywhere but on the PC, whose page cannot reach YouTube's image
/// hosts and asks the desktop wrapper (set once by `lib/host/host_web.dart`).
///
/// Apply it only where an image is shown: a stored address stays the real one.
String Function(String url) coverRoute = directCover;

/// The address as it is.
String directCover(String url) => url;
