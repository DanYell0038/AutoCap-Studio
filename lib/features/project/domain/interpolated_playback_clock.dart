/// High-frequency interpolated playback clock that bridges coarse (~150–250ms)
/// `media_kit` position stream ticks into smooth 60fps timeline positions so
/// live captions stay locked to the narrator's voice.
class InterpolatedPlaybackClock {
  static const Duration defaultDriftThreshold = Duration(milliseconds: 40);

  int _anchorTimelineUs = 0;
  int _anchorRealUs = 0;
  double _playbackSpeed = 1.0;
  bool _isRunning = false;

  bool get isRunning => _isRunning;
  double get playbackSpeed => _playbackSpeed;

  /// Snaps the clock anchor immediately (called on play, pause, seek, speed
  /// change, or clip boundary transition).
  void anchor({
    required Duration timelinePosition,
    required int nowUs,
    required double playbackSpeed,
    required bool isRunning,
  }) {
    _anchorTimelineUs = timelinePosition.isNegative
        ? 0
        : timelinePosition.inMicroseconds;
    _anchorRealUs = nowUs;
    _playbackSpeed = playbackSpeed > 0 ? playbackSpeed : 1.0;
    _isRunning = isRunning;
  }

  /// Computes the smooth interpolated timeline position at wall-clock [nowUs],
  /// clamped to `[0, maxDuration]`.
  ///
  /// Note: timeline position is already in output-timeline seconds (1.0s of
  /// wall-clock playback advances the output timeline by 1.0s regardless of
  /// clip speed, while source clip position advances by `playbackSpeed`).
  Duration sample({required int nowUs, required Duration maxDuration}) {
    final maxUs = maxDuration.isNegative ? 0 : maxDuration.inMicroseconds;
    if (!_isRunning) {
      return Duration(microseconds: _anchorTimelineUs.clamp(0, maxUs));
    }
    final elapsedRealUs = nowUs - _anchorRealUs;
    final rawUs = _anchorTimelineUs + (elapsedRealUs > 0 ? elapsedRealUs : 0);
    return Duration(microseconds: rawUs.clamp(0, maxUs));
  }

  /// Reconciles an incoming coarse `media_kit` [streamOutputPosition].
  ///
  /// Re-anchors ONLY when `|interpolated - streamOutputPosition| > driftThreshold`
  /// (default `40ms`), avoiding micro-jitter while tracking real decoder drift.
  /// Returns `true` if re-anchored.
  bool reconcile({
    required Duration streamOutputPosition,
    required int nowUs,
    required Duration maxDuration,
    Duration driftThreshold = defaultDriftThreshold,
  }) {
    final predicted = sample(nowUs: nowUs, maxDuration: maxDuration);
    final driftUs =
        (predicted.inMicroseconds - streamOutputPosition.inMicroseconds).abs();
    if (driftUs > driftThreshold.inMicroseconds) {
      anchor(
        timelinePosition: streamOutputPosition,
        nowUs: nowUs,
        playbackSpeed: _playbackSpeed,
        isRunning: _isRunning,
      );
      return true;
    }
    return false;
  }
}
