import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:playify/playify.dart' as playify;
import 'package:rxdart/rxdart.dart';
import 'package:sweyer/logic/models/song.dart';
import 'package:sweyer/logic/player/sweyer_player.dart';

/// Player implementation backed by Playify and Apple's system music player.
class AppleMusicPlayer implements SweyerPlayer {
  AppleMusicPlayer({required this._currentSongDuration});

  static const _positionUpdateInterval = Duration(seconds: 1);

  // Position polling can lag behind the stopped event by one interval plus
  // method-channel and scheduling latency.
  static const _playbackCompletionTolerance = Duration(seconds: 2);

  final playify.Playify _playify = playify.Playify.instance;
  final ValueGetter<Duration> _currentSongDuration;
  final BehaviorSubject<bool> _playingSubject = BehaviorSubject.seeded(false);
  final BehaviorSubject<Duration> _positionSubject = BehaviorSubject.seeded(Duration.zero);
  final BehaviorSubject<ProcessingState> _processingStateSubject = BehaviorSubject.seeded(ProcessingState.idle);
  final BehaviorSubject<LoopMode> _loopModeSubject = BehaviorSubject.seeded(LoopMode.off);
  late final Stream<bool> _loopingStream = _loopModeSubject.stream.map((mode) => mode == LoopMode.one).distinct();

  StreamSubscription<playify.PlayifyStatus>? _statusSubscription;
  Song? _pendingSong;
  Timer? _positionUpdateTimer;
  bool _preparing = false;
  bool _positionUpdateInFlight = false;
  int _positionRevision = 0;
  int _loopModeRevision = 0;
  int _loopModeRequest = 0;

  /// Follow an existing system session without replacing its queue or seeking.
  /// Otherwise restore Sweyer's state, locally if another song is playing.
  Future<Song?> attachToActivePlayback(List<Song> queue, Song lastSong) async {
    int? sourceId;
    try {
      // The status stream may not have delivered its first event at startup.
      if (!await _playify.isPlaying()) {
        return null;
      }
      // Playify always requests artwork. Only the persistent ID is needed here.
      final item = await _playify.nowPlaying(coverArtSize: 16);
      sourceId = item == null ? null : int.tryParse(item.song.songID);
    } catch (error) {
      debugPrint('Failed to read Apple Music playback on startup: $error');
    }

    if (sourceId != null) {
      // Preserve the saved occurrence when a queue contains duplicates.
      final match = lastSong.sourceId == sourceId
          ? lastSong
          : queue.where((song) => song.sourceId == sourceId).firstOrNull;
      if (match != null) {
        _listenToStatus();
        _handleStatus(playify.PlayifyStatus.playing);
        return match;
      }
    }

    // An unrelated or unidentified song is playing. Keep the saved selection
    // local until the user actually starts playback in Sweyer.
    _pendingSong = lastSong;
    return null;
  }

  void _listenToStatus() {
    if (!_playingSubject.isClosed) {
      _statusSubscription ??= _playify.statusStream.listen(_handleStatus);
    }
  }

  void _handleStatus(playify.PlayifyStatus status) {
    unawaited(_updateLoopMode());
    final wasPlaying = playing;
    final isPlaying = _mapStatusToPlaying(status);
    if (!_playingSubject.isClosed && _playingSubject.value != isPlaying) {
      _playingSubject.add(isPlaying);
    }

    final songDuration = _currentSongDuration();
    final reachedEnd =
        !_preparing &&
        wasPlaying &&
        songDuration > Duration.zero &&
        position + _playbackCompletionTolerance >= songDuration;
    final processingState = switch (status) {
      playify.PlayifyStatus.stopped => reachedEnd ? ProcessingState.completed : ProcessingState.idle,
      playify.PlayifyStatus.playing ||
      playify.PlayifyStatus.paused ||
      playify.PlayifyStatus.interrupted ||
      playify.PlayifyStatus.seekingForward ||
      playify.PlayifyStatus.seekingBackward => ProcessingState.ready,
      playify.PlayifyStatus.unknown => ProcessingState.loading,
    };
    if (!_processingStateSubject.isClosed && _processingStateSubject.value != processingState) {
      _processingStateSubject.add(processingState);
    }

    if (isPlaying) {
      _startPositionUpdates();
    } else {
      _stopPositionUpdates();
      unawaited(_updatePosition());
    }
  }

  bool _mapStatusToPlaying(playify.PlayifyStatus status) =>
      status == playify.PlayifyStatus.playing ||
      status == playify.PlayifyStatus.seekingBackward ||
      status == playify.PlayifyStatus.seekingForward;

  void _startPositionUpdates() {
    if (_positionUpdateTimer != null) {
      return;
    }
    unawaited(_updatePosition());
    _positionUpdateTimer = Timer.periodic(_positionUpdateInterval, (_) => unawaited(_updatePosition()));
  }

  void _stopPositionUpdates() {
    _positionUpdateTimer?.cancel();
    _positionUpdateTimer = null;
  }

  Future<void> _updatePosition() async {
    if (_positionUpdateInFlight) {
      return;
    }
    _positionUpdateInFlight = true;
    final revision = _positionRevision;
    try {
      final seconds = await _playify.getPlaybackTime();
      if (!seconds.isFinite || seconds < 0) {
        return;
      }
      if (revision == _positionRevision && !_positionSubject.isClosed) {
        _positionSubject.add(Duration(milliseconds: (seconds * 1000).round()));
      }
    } catch (error) {
      debugPrint('Failed to update Apple Music playback position: $error');
    } finally {
      _positionUpdateInFlight = false;
    }
  }

  Future<void> _updateLoopMode() async {
    final revision = _loopModeRevision;
    final request = ++_loopModeRequest;
    try {
      final mode = switch (await _playify.getRepeatMode()) {
        playify.Repeat.none => LoopMode.off,
        playify.Repeat.one => LoopMode.one,
        playify.Repeat.all => LoopMode.all,
      };
      if (request == _loopModeRequest &&
          revision == _loopModeRevision &&
          !_loopModeSubject.isClosed &&
          _loopModeSubject.value != mode) {
        _loopModeSubject.add(mode);
      }
    } catch (error) {
      debugPrint('Failed to update Apple Music repeat mode: $error');
    }
  }

  @override
  Future<void> dispose() async {
    _stopPositionUpdates();
    await _statusSubscription?.cancel();
    await Future.wait([
      _playingSubject.close(),
      _positionSubject.close(),
      _processingStateSubject.close(),
      _loopModeSubject.close(),
    ]);
  }

  @override
  Future<PlayResult> play() async {
    try {
      final pending = _pendingSong;
      if (pending != null) {
        await _prepareSong(pending);
        if (!identical(_pendingSong, pending) || _playingSubject.isClosed) {
          // A newer selection superseded this play request.
          return const PlaySuccess();
        }
        _pendingSong = null;
        _listenToStatus();
        await Future.wait([seek(position), setLoopMode(_loopModeSubject.value)]);
      }
      await _playify.play();
      return const PlaySuccess();
    } on PlatformException catch (error, stackTrace) {
      return PlayFailure(error, stackTrace);
    }
  }

  @override
  Future<void> pause() async {
    if (_pendingSong == null) {
      await _playify.pause();
    }
  }

  @override
  Future<void> stop() => pause();

  @override
  Future<void> seek(Duration position) async {
    final revision = ++_positionRevision;
    if (_pendingSong == null) {
      await _playify.setPlaybackTime(position.inMilliseconds / 1000);
    }
    if (revision == _positionRevision && !_positionSubject.isClosed) {
      _positionSubject.add(position);
    }
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    final revision = ++_loopModeRevision;
    final playifyMode = switch (mode) {
      LoopMode.off => playify.Repeat.none,
      LoopMode.one => playify.Repeat.one,
      LoopMode.all => playify.Repeat.all,
    };
    if (_pendingSong == null) {
      await _playify.setRepeatMode(playifyMode);
    }
    if (revision == _loopModeRevision && !_loopModeSubject.isClosed) {
      _loopModeSubject.add(mode);
    }
  }

  @override
  Future<SetSongResult> setSong(Song song) async {
    _positionRevision++;
    if (!_positionSubject.isClosed) {
      _positionSubject.add(Duration.zero);
    }
    if (_pendingSong != null) {
      _pendingSong = song;
      return const SetSongSuccess();
    }
    try {
      await _prepareSong(song);
      _listenToStatus();
      return const SetSongSuccess();
    } on PlatformException catch (error, stackTrace) {
      return SetSongFailure(error, stackTrace);
    }
  }

  Future<void> _prepareSong(Song song) async {
    final songId = song.sourceId.toString();
    _preparing = true;
    try {
      await _playify.setQueue(songIDs: [songId], startID: songId, startPlaying: false);
    } finally {
      _preparing = false;
    }
    if (!_processingStateSubject.isClosed) {
      _processingStateSubject.add(ProcessingState.ready);
    }
  }

  @override
  Stream<bool> get playingStream => _playingSubject.stream;

  @override
  Stream<Duration> get positionStream => _positionSubject.stream;

  @override
  Stream<ProcessingState> get processingStateStream => _processingStateSubject.stream;

  @override
  Stream<bool> get loopingStream => _loopingStream;

  @override
  bool get playing => _playingSubject.value;

  @override
  Duration get position => _positionSubject.value;

  @override
  Duration get bufferedPosition => _positionSubject.value;

  @override
  ProcessingState get processingState => _processingStateSubject.value;

  @override
  bool get looping => _loopModeSubject.value == LoopMode.one;

  @override
  double get speed => 1;
}
