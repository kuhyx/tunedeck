part of 'audio_handler.dart';

/// Audio focus: a transient loss (call, navigation prompt) pauses and
/// resumes after; a permanent one (another player, e.g. a workout app's cue)
/// or unplugged headphones pause for good, keeping the playhead for PLAY.
mixin _Focus on _HandlerCore {
  @override
  void _onInterruption(Interruption interruption) {
    switch (interruption) {
      case Interruption.transient:
        if (!_engine.playing) return;
        _resumeOnFocus = true;
        unawaited(_engine.pause());
      case Interruption.permanent || Interruption.noisy:
        _resumeOnFocus = false;
        if (_engine.playing) unawaited(_engine.pause());
      case Interruption.ended:
        if (_resumeOnFocus) unawaited(_engine.play());
        _resumeOnFocus = false;
    }
  }
}
