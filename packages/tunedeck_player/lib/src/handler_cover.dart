part of 'audio_handler.dart';

/// The media session's item, with the cover from the downloaded file: that
/// one also shows on the lock screen without a network.
extension on _HandlerCore {
  void _show(QueueItem item, {Duration? duration}) {
    final shown = item.toMediaItem(duration: duration);
    mediaItem.add(_cover == null ? shown : shown.copyWith(artUri: _cover));
  }

  Future<void> _findCover(QueueItem item, int token) async {
    final path = item.coverPath;
    if (path == null) return;
    final cover = await coverFile(path);
    if (cover == null || token != _token) return;
    _cover = cover;
    final shown = mediaItem.value;
    if (shown?.id == item.id) mediaItem.add(shown!.copyWith(artUri: cover));
  }
}
