/// Callback types shared by every library screen.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Start playing [queue] at [index]; wired to the player by the app.
typedef PlayTracks = void Function(List<Track> queue, int index);
