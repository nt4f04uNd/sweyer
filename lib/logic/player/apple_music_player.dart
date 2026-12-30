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
  AppleMusicPlayer({required this._currentSong, required this._resolveSong, required this._onSongChanged});

  static const _positionUpdateInterval = Duration(seconds: 1);

  // Position polling can lag behind the stopped event by one interval plus
  // method-channel and scheduling latency.
  static const _playbackCompletionTolerance = Duration(seconds: 2);

  final playify.Playify _playify = playify.Playify.instance;
  final ValueGetter<Song?> _currentSong;
  final Song? Function(int) _resolveSong;
  final ValueChanged<Song> _onSongChanged;
  final BehaviorSubject<bool> _playingSubject = BehaviorSubject.seeded(false);
  // A widget can change the selection without calling setSong.
  final _positionSubject = BehaviorSubject<({int songId, Duration position})>();
  final BehaviorSubject<ProcessingState> _processingStateSubject = BehaviorSubject.seeded(ProcessingState.idle);
  final BehaviorSubject<LoopMode> _loopModeSubject = BehaviorSubject.seeded(LoopMode.off);
  late final Stream<bool> _loopingStream = _loopModeSubject.stream.map((mode) => mode == LoopMode.one).distinct();

  StreamSubscription<playify.PlayifyStatus>? _statusSubscription;
  // Leave unrelated system playback alone until the user presses Play.
  bool _localOnly = false;
  Timer? _positionUpdateTimer;
  bool _preparing = false;
  bool _positionUpdateInFlight = false;
  int _positionRevision = 0;
  int _playRequest = 0;
  int _loopModeRevision = 0;
  int _loopModeRequest = 0;

  @override
  Future<Song?> init() async {
    try {
      final snapshot = await _playify.getPlaybackSnapshot();
      if (!snapshot.playing) return null;
      final song = _songFor(snapshot.songID);
      if (song != null) {
        _publishPosition(song, snapshot.position);
        _listenToStatus();
        _handleStatus(playify.PlayifyStatus.playing);
        return song;
      }
    } on PlatformException catch (error) {
      debugPrint('Failed to read Apple Music playback on startup: $error');
    }
    _localOnly = true;
    return null;
  }

  Song? _songFor(String? songId) {
    final id = songId == null ? null : int.tryParse(songId);
    if (id == null) return null;
    final current = _currentSong();
    return current?.sourceId == id ? current : _resolveSong(id);
  }

  void _listenToStatus() {
    if (!_playingSubject.isClosed) {
      _statusSubscription ??= _playify.statusStream.listen(_handleStatus);
    }
  }

  void _handleStatus(playify.PlayifyStatus status) {
    if (_localOnly) return;
    unawaited(_updateLoopMode());
    final wasPlaying = playing;
    final isPlaying = _mapStatusToPlaying(status);
    if (!_playingSubject.isClosed && _playingSubject.value != isPlaying) {
      _playingSubject.add(isPlaying);
    }

    final songDuration = Duration(milliseconds: _currentSong()?.duration ?? 0);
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
    }
    // Playify sends the same status again when the system changes tracks.
    if (!isPlaying || wasPlaying) unawaited(_updatePosition());
  }

  bool _mapStatusToPlaying(playify.PlayifyStatus status) =>
      status == playify.PlayifyStatus.playing ||
      status == playify.PlayifyStatus.seekingBackward ||
      status == playify.PlayifyStatus.seekingForward;

  void _startPositionUpdates() {
    if (_positionUpdateTimer != null) {
      return;
    }
    _positionUpdateTimer = Timer.periodic(_positionUpdateInterval, (_) => unawaited(_updatePosition()));
  }

  void _stopPositionUpdates() {
    _positionUpdateTimer?.cancel();
    _positionUpdateTimer = null;
  }

  Future<void> _updatePosition() async {
    if (_positionUpdateInFlight || _preparing) {
      return;
    }
    _positionUpdateInFlight = true;
    final revision = _positionRevision;
    try {
      final snapshot = await _playify.getPlaybackSnapshot();
      if (revision != _positionRevision || _positionSubject.isClosed) return;
      final song = _songFor(snapshot.songID);
      if (song == null) {
        if (snapshot.playing) {
          _localOnly = true;
          _stopPositionUpdates();
          _playingSubject.add(false);
        }
        return;
      }
      if (song.id != _currentSong()?.id) _onSongChanged(song);
      _publishPosition(song, snapshot.position);
    } catch (error) {
      debugPrint('Failed to update Apple Music playback position: $error');
    } finally {
      _positionUpdateInFlight = false;
    }
  }

  void _publishPosition(Song song, double seconds) {
    if (seconds.isFinite && seconds >= 0) {
      _positionSubject.add((songId: song.id, position: Duration(milliseconds: (seconds * 1000).round())));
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
    _playRequest++;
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
      if (_localOnly) {
        final song = _currentSong();
        if (song == null) return const PlayInterrupted();
        final request = ++_playRequest;
        bool cancelled() => request != _playRequest || song.id != _currentSong()?.id;
        await _prepareSong(song);
        if (cancelled()) return const PlayInterrupted();
        await Future.wait([
          _playify.setPlaybackTime(position.inMilliseconds / 1000),
          _playify.setRepeatMode(_playifyMode(_loopModeSubject.value)),
        ]);
        if (cancelled()) return const PlayInterrupted();
        _localOnly = false;
        _listenToStatus();
      }
      await _playify.play();
      return const PlaySuccess();
    } on PlatformException catch (error, stackTrace) {
      return PlayFailure(error, stackTrace);
    }
  }

  @override
  Future<void> pause() async {
    _playRequest++;
    if (!_localOnly) {
      await _playify.pause();
    }
  }

  @override
  Future<void> stop() => pause();

  @override
  Future<void> seek(Duration position) async {
    final song = _currentSong();
    if (song == null) return;
    final revision = ++_positionRevision;
    if (!_localOnly) {
      await _playify.setPlaybackTime(position.inMilliseconds / 1000);
    }
    if (revision == _positionRevision && !_positionSubject.isClosed) {
      _positionSubject.add((songId: song.id, position: position));
    }
  }

  @override
  Future<void> setSpeed(double speed) async {}

  playify.Repeat _playifyMode(LoopMode mode) => switch (mode) {
    LoopMode.off => playify.Repeat.none,
    LoopMode.one => playify.Repeat.one,
    LoopMode.all => playify.Repeat.all,
  };

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    final revision = ++_loopModeRevision;
    if (!_localOnly) {
      await _playify.setRepeatMode(_playifyMode(mode));
    }
    if (revision == _loopModeRevision && !_loopModeSubject.isClosed) {
      _loopModeSubject.add(mode);
    }
  }

  @override
  Future<SetSongResult> setSong(Song song) async {
    _playRequest++;
    _positionRevision++;
    if (!_positionSubject.isClosed) {
      _positionSubject.add((songId: song.id, position: Duration.zero));
    }
    if (_localOnly) {
      return const SetSongDeferred();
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
  Stream<Duration> get positionStream =>
      _positionSubject.stream.where((event) => event.songId == _currentSong()?.id).map((event) => event.position);

  @override
  Stream<ProcessingState> get processingStateStream => _processingStateSubject.stream;

  @override
  Stream<bool> get loopingStream => _loopingStream;

  @override
  bool get playing => _playingSubject.value;

  @override
  Duration get position {
    final latest = _positionSubject.valueOrNull;
    return latest != null && latest.songId == _currentSong()?.id ? latest.position : Duration.zero;
  }

  @override
  Duration get bufferedPosition => position;

  @override
  ProcessingState get processingState => _processingStateSubject.value;

  @override
  bool get looping => _loopModeSubject.value == LoopMode.one;

  @override
  double get speed => 1;
}
