import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../domain/interpolated_playback_clock.dart';
import '../domain/music_track.dart';
import '../domain/project.dart';
import '../domain/timeline_math.dart';
import 'project_controller.dart';

/// Set to `true` in `main.dart` after `MediaKit.ensureInitialized()`.
/// Stays `false` in headless widget tests so tests don't require native mpv.
final mediaKitAvailableProvider = Provider<bool>((ref) => false);

/// Immutable transport playback state.
@immutable
class PlaybackState {
  const PlaybackState({
    this.position = Duration.zero,
    this.isPlaying = false,
    this.activeClipIndex = 0,
  });

  final Duration position;
  final bool isPlaying;
  final int activeClipIndex;

  PlaybackState copyWith({
    Duration? position,
    bool? isPlaying,
    int? activeClipIndex,
  }) {
    return PlaybackState(
      position: position ?? this.position,
      isPlaying: isPlaying ?? this.isPlaying,
      activeClipIndex: activeClipIndex ?? this.activeClipIndex,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlaybackState &&
        other.position == position &&
        other.isPlaying == isPlaying &&
        other.activeClipIndex == activeClipIndex;
  }

  @override
  int get hashCode => Object.hash(position, isPlaying, activeClipIndex);
}

/// Coordinates seamless multi-clip video playback (with pitch-preserved speed),
/// an independent `1.0x` background music player via `media_kit`, and a 60fps
/// interpolated playback clock that eliminates coarse ~150–250ms caption lag.
class PlaybackController extends Notifier<PlaybackState> {
  Player? _videoPlayer;
  VideoController? _videoController;
  Player? _musicPlayer;

  StreamSubscription<Duration>? _videoPosSub;
  StreamSubscription<bool>? _videoCompletedSub;

  final Stopwatch _wallClock = Stopwatch()..start();
  final InterpolatedPlaybackClock _clock = InterpolatedPlaybackClock();
  Timer? _syncTimer;

  String? _loadedVideoPath;
  String? _loadedMusicPath;
  int _activeClipIndex = 0;
  bool _isTransitioningClip = false;
  bool _isSeeking = false;

  /// Hardware-accelerated video controller for [VideoStage], or `null` when
  /// running headless tests.
  VideoController? get videoController => _videoController;

  @override
  PlaybackState build() {
    final useMediaKit = ref.read(mediaKitAvailableProvider);
    if (useMediaKit) {
      _initPlayers();
    }

    ref.listen<Project>(projectControllerProvider, _onProjectChanged);
    ref.onDispose(_disposePlayers);
    return const PlaybackState();
  }

  void _initPlayers() {
    _videoPlayer = Player(
      configuration: const PlayerConfiguration(title: 'AutoCap Video'),
    );
    _videoController = VideoController(_videoPlayer!);
    _musicPlayer = Player(
      configuration: const PlayerConfiguration(title: 'AutoCap Music'),
    );

    _videoPosSub = _videoPlayer!.stream.position.listen(_onVideoPosition);
    _videoCompletedSub = _videoPlayer!.stream.completed.listen(
      _onVideoCompleted,
    );
  }

  void _disposePlayers() {
    _stopSyncTimer();
    unawaited(_videoPosSub?.cancel());
    unawaited(_videoCompletedSub?.cancel());
    unawaited(_videoPlayer?.dispose());
    unawaited(_musicPlayer?.dispose());
    _videoPlayer = null;
    _videoController = null;
    _musicPlayer = null;
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _onClockTick(),
    );
  }

  void _stopSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = null;
  }

  void _onClockTick() {
    if (!state.isPlaying || _isTransitioningClip || _isSeeking) return;
    final project = ref.read(projectControllerProvider);
    if (project.clips.isEmpty) {
      _stopSyncTimer();
      return;
    }

    final smoothPos = _clock.sample(
      nowUs: _wallClock.elapsedMicroseconds,
      maxDuration: project.outputDuration,
    );
    if (smoothPos != state.position) {
      state = state.copyWith(
        position: smoothPos,
        activeClipIndex: _activeClipIndex,
      );
    }
  }

  void _anchorClock(
    Duration pos, {
    required double speed,
    required bool running,
  }) {
    _clock.anchor(
      timelinePosition: pos,
      nowUs: _wallClock.elapsedMicroseconds,
      playbackSpeed: speed,
      isRunning: running,
    );
    if (running && _videoPlayer != null) {
      _startSyncTimer();
    } else {
      _stopSyncTimer();
    }
  }

  void _onProjectChanged(Project? previous, Project next) {
    final maxOut = next.outputDuration;
    if (state.position > maxOut) {
      state = state.copyWith(position: maxOut);
    }

    final videoPlayer = _videoPlayer;
    final musicPlayer = _musicPlayer;
    if (videoPlayer == null || musicPlayer == null) {
      return;
    }

    // 1. Live speed update (ONLY video player changes; music stays at 1.0x!).
    if (previous?.playbackSpeed != next.playbackSpeed) {
      unawaited(videoPlayer.setRate(next.playbackSpeed));
      // Re-scale current timeline position proportionally so we stay on the
      // same video frame and re-anchor the 60fps clock cleanly.
      final prevSpeed = previous?.playbackSpeed ?? 1.0;
      final scaledPosUs =
          (state.position.inMicroseconds * prevSpeed / next.playbackSpeed)
              .round()
              .clamp(0, next.outputDuration.inMicroseconds);
      final scaledPos = Duration(microseconds: scaledPosUs);
      state = state.copyWith(position: scaledPos);
      _anchorClock(
        scaledPos,
        speed: next.playbackSpeed,
        running: state.isPlaying,
      );
    }

    // 2. Video volume / mute update.
    if (previous?.videoVolume != next.videoVolume ||
        previous?.videoMuted != next.videoMuted) {
      final vol = next.videoMuted ? 0.0 : (next.videoVolume * 100.0);
      unawaited(videoPlayer.setVolume(vol));
    }

    // 3. Music track added, changed, removed, volume or startOffset updated.
    final prevMusic = previous?.music;
    final nextMusic = next.music;
    if (prevMusic != nextMusic) {
      unawaited(
        _syncMusicToProject(nextMusic, state.position, state.isPlaying),
      );
    }

    // 4. Clips modified (added, removed, reordered, trimmed).
    if (previous?.clips != next.clips) {
      if (next.clips.isEmpty) {
        _loadedVideoPath = null;
        _activeClipIndex = 0;
        _stopSyncTimer();
        unawaited(videoPlayer.pause());
        unawaited(musicPlayer.pause());
        state = const PlaybackState();
      } else {
        _anchorClock(
          state.position,
          speed: next.playbackSpeed,
          running: state.isPlaying,
        );
        unawaited(
          _loadAndSeekVideo(next, state.position, play: state.isPlaying),
        );
      }
    }
  }

  void _onVideoPosition(Duration sourcePos) {
    if (_isTransitioningClip || _isSeeking) return;
    final project = ref.read(projectControllerProvider);
    if (project.clips.isEmpty || _activeClipIndex >= project.clips.length) {
      return;
    }

    final clip = project.clips[_activeClipIndex];
    final outputTime = TimelineMath.sourceToOutputTime(
      clips: project.clips,
      clipIndex: _activeClipIndex,
      sourcePosition: sourcePos,
      playbackSpeed: project.playbackSpeed,
    );

    if (state.isPlaying) {
      // Smoothly reconcile interpolated clock ONLY if decoder drifts > 40ms.
      final reconciled = _clock.reconcile(
        streamOutputPosition: outputTime,
        nowUs: _wallClock.elapsedMicroseconds,
        maxDuration: project.outputDuration,
      );
      if (reconciled) {
        state = state.copyWith(
          position: outputTime,
          activeClipIndex: _activeClipIndex,
        );
      }
    } else {
      state = state.copyWith(
        position: outputTime,
        activeClipIndex: _activeClipIndex,
      );
    }

    // Check if the current clip has reached its trimmed end.
    const boundaryTolerance = Duration(milliseconds: 40);
    if (state.isPlaying && sourcePos >= clip.trimEnd - boundaryTolerance) {
      unawaited(_handleClipBoundary(project));
    }
  }

  void _onVideoCompleted(bool completed) {
    if (!completed || _isTransitioningClip || !state.isPlaying) return;
    final project = ref.read(projectControllerProvider);
    if (project.clips.isEmpty) return;
    unawaited(_handleClipBoundary(project));
  }

  /// Advances seamlessly from Clip N -> Clip N+1 WITHOUT interrupting the
  /// independent 1.0x music player. On the final clip, pauses both together.
  Future<void> _handleClipBoundary(Project project) async {
    if (_isTransitioningClip) return;
    _isTransitioningClip = true;
    try {
      final nextIndex = _activeClipIndex + 1;
      if (nextIndex < project.clips.length) {
        // Seamless clip handoff: music player keeps playing uninterrupted!
        _activeClipIndex = nextIndex;
        final nextClip = project.clips[nextIndex];
        final clipStartOut = TimelineMath.sourceToOutputTime(
          clips: project.clips,
          clipIndex: nextIndex,
          sourcePosition: nextClip.trimStart,
          playbackSpeed: project.playbackSpeed,
        );
        await _openVideoClip(
          nextClip.path,
          seekTo: nextClip.trimStart,
          speed: project.playbackSpeed,
          volume: project.videoMuted ? 0.0 : project.videoVolume * 100.0,
          play: true,
        );
        _anchorClock(clipStartOut, speed: project.playbackSpeed, running: true);
        state = state.copyWith(
          position: clipStartOut,
          activeClipIndex: nextIndex,
        );
      } else {
        // Final clip finished: cleanly pause BOTH video and music together.
        _stopSyncTimer();
        await _videoPlayer?.pause();
        await _musicPlayer?.pause();
        _anchorClock(
          project.outputDuration,
          speed: project.playbackSpeed,
          running: false,
        );
        state = state.copyWith(
          isPlaying: false,
          position: project.outputDuration,
        );
      }
    } finally {
      _isTransitioningClip = false;
    }
  }

  void togglePlay() {
    setPlaying(!state.isPlaying);
  }

  void setPlaying(bool play) {
    if (state.isPlaying == play) return;
    final project = ref.read(projectControllerProvider);

    if (_videoPlayer == null || _musicPlayer == null) {
      state = state.copyWith(isPlaying: play);
      return;
    }

    if (project.clips.isEmpty) {
      _stopSyncTimer();
      state = state.copyWith(isPlaying: false);
      return;
    }

    var targetPos = state.position;
    if (play &&
        project.outputDuration > Duration.zero &&
        targetPos >=
            project.outputDuration - const Duration(milliseconds: 50)) {
      targetPos = Duration.zero;
    }

    state = state.copyWith(isPlaying: play, position: targetPos);
    _anchorClock(targetPos, speed: project.playbackSpeed, running: play);
    unawaited(_applyPlayState(project, targetPos, play));
  }

  Future<void> _applyPlayState(
    Project project,
    Duration targetPos,
    bool play,
  ) async {
    if (play) {
      await _loadAndSeekVideo(project, targetPos, play: true);
      await _syncMusicToProject(project.music, targetPos, true);
      _anchorClock(targetPos, speed: project.playbackSpeed, running: true);
    } else {
      _stopSyncTimer();
      await _videoPlayer?.pause();
      await _musicPlayer?.pause();
    }
  }

  void seekTo(Duration target) {
    final project = ref.read(projectControllerProvider);
    final maxUs = project.outputDuration.inMicroseconds;
    final clampedUs = target.inMicroseconds.clamp(0, maxUs);
    final clamped = Duration(microseconds: clampedUs);

    final loc = TimelineMath.resolveOutputTime(
      clips: project.clips,
      playbackSpeed: project.playbackSpeed,
      outputTime: clamped,
    );

    state = state.copyWith(
      position: clamped,
      activeClipIndex: loc?.clipIndex ?? 0,
    );
    _anchorClock(
      clamped,
      speed: project.playbackSpeed,
      running: state.isPlaying,
    );

    if (_videoPlayer != null &&
        _musicPlayer != null &&
        project.clips.isNotEmpty) {
      unawaited(_seekBoth(project, clamped));
    }
  }

  void seekBy(Duration delta) {
    seekTo(state.position + delta);
  }

  Future<void> _seekBoth(Project project, Duration outputTime) async {
    _isSeeking = true;
    try {
      await _loadAndSeekVideo(project, outputTime, play: state.isPlaying);
      await _syncMusicToProject(project.music, outputTime, state.isPlaying);
      _anchorClock(
        outputTime,
        speed: project.playbackSpeed,
        running: state.isPlaying,
      );
    } finally {
      _isSeeking = false;
    }
  }

  Future<void> _loadAndSeekVideo(
    Project project,
    Duration outputTime, {
    required bool play,
  }) async {
    final loc = TimelineMath.resolveOutputTime(
      clips: project.clips,
      playbackSpeed: project.playbackSpeed,
      outputTime: outputTime,
    );
    if (loc == null) return;

    _activeClipIndex = loc.clipIndex;
    await _openVideoClip(
      loc.clip.path,
      seekTo: loc.sourcePosition,
      speed: project.playbackSpeed,
      volume: project.videoMuted ? 0.0 : project.videoVolume * 100.0,
      play: play,
    );
  }

  Future<void> _openVideoClip(
    String path, {
    required Duration seekTo,
    required double speed,
    required double volume,
    required bool play,
  }) async {
    final player = _videoPlayer;
    if (player == null) return;

    if (_loadedVideoPath != path) {
      _loadedVideoPath = path;
      await player.open(Media(path), play: false);
    }
    await player.setRate(speed);
    await player.setVolume(volume);
    await player.seek(seekTo);
    if (play) {
      await player.play();
    } else {
      await player.pause();
    }
  }

  Future<void> _syncMusicToProject(
    MusicTrack? music,
    Duration outputTime,
    bool play,
  ) async {
    final player = _musicPlayer;
    if (player == null) return;

    if (music == null) {
      _loadedMusicPath = null;
      await player.pause();
      return;
    }

    if (_loadedMusicPath != music.path) {
      _loadedMusicPath = music.path;
      await player.open(Media(music.path), play: false);
    }

    // Background music ALWAYS plays at independent 1.0x speed.
    await player.setRate(1.0);
    await player.setVolume(music.volume * 100.0);

    final targetMusicPos = TimelineMath.musicPositionForOutputTime(
      music: music,
      outputTime: outputTime,
    );
    if (targetMusicPos == null) {
      await player.pause();
      return;
    }

    await player.seek(targetMusicPos);
    if (play) {
      await player.play();
    } else {
      await player.pause();
    }
  }
}

final playbackControllerProvider =
    NotifierProvider<PlaybackController, PlaybackState>(PlaybackController.new);
