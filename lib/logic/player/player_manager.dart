import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';
import 'package:sweyer/sweyer.dart';

/// Manager for player functionality that handles business logic
/// and uses SweyerPlayer for actual playback.
class PlayerManager implements PlaybackController {
  PlayerManager._()
    : _player = SweyerPlayer.create(
        currentSong: () => PlaybackControl.instance.currentSongNullable,
        resolveSong: _resolveSong,
        onSongChanged: PlaybackControl.instance.changeSong,
      );

  static PlayerManager? _instance;
  static PlayerManager get instance {
    return _instance ??= PlayerManager._();
  }

  static PlayerManager? get instanceIfInitialized {
    return _instance;
  }

  final SweyerPlayer _player;
  static AudioHandler? handler;
  StreamSubscription<ProcessingState>? _processingStateSubscription;
  StreamSubscription<Duration>? _positionSubscription;

  /// Updates service state media item.
  void updateServiceMediaItem() {
    final song = PlaybackControl.instance.currentSongNullable;
    final audioHandler = handler;
    if (song != null && audioHandler != null && audioHandler.running) {
      audioHandler.mediaItem.add(song.toMediaItem());
    }
  }

  Future<void> init() async {
    await _initPlayback();

    // Apple Music owns the iOS Now Playing session while playback uses the
    // system music player. Initializing audio_service there would register a
    // second, competing media session without making Sweyer its owner.
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      // Reinitialize the AudioHandler if it already exists. Otherwise it is
      // initialized by the AudioService. The AudioService must only ever be
      // initialized once per process, but the handler depends on the PlayerManager,
      // which can be disposed and recreated.
      await handler?._reinitialize(this);
      handler ??= await AudioService.init(
        builder: () {
          return AudioHandler(PlayerManager.instance);
        },
        config: AudioServiceConfig(
          androidResumeOnClick: true,
          androidNotificationChannelName: staticl10n.playback,
          androidNotificationChannelDescription: staticl10n.playbackControls,
          // notificationColor,
          androidNotificationIcon: 'drawable/round_music_note',
          androidShowNotificationBadge: false,
          androidNotificationClickStartsActivity: true,
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: true,
          // artDownscaleWidth,
          // artDownscaleHeight,
          fastForwardInterval: const Duration(seconds: 5),
          rewindInterval: const Duration(seconds: 5),
          preloadArtwork: false,
          // androidBrowsableRootExtras,
        ),
      );
    }

    await _processingStateSubscription?.cancel();
    _processingStateSubscription = _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        // Play next track if not in loop mode, in loop mode this event is not triggered.
        playNext();
      }
    });

    await _positionSubscription?.cancel();
    _positionSubscription = _player.positionStream.listen((position) {
      Prefs.songPosition.set(position.inSeconds);
    });
  }

  Future<void> dispose() async {
    _instance = null;
    await Future.wait(
      [
        handler?.dispose(),
        _processingStateSubscription?.cancel(),
        _positionSubscription?.cancel(),
        _player.dispose(),
      ].nonNulls,
    );
  }

  /// Connects the player to the queue after loading the saved queue and songs.
  /// An existing session already has its own position and repeat mode.
  Future<void> _initPlayback() async {
    final active = await _player.init();
    final song = active ?? _lastSong;
    if (song == null) return;
    PlaybackControl.instance.changeSong(song);
    if (active != null) return;

    await _prepareSong(song);
    await Future.wait([
      _player.seek(Duration(seconds: Prefs.songPosition.get())),
      _player.setLoopMode(Prefs.loopMode.get() ? LoopMode.one : LoopMode.off),
    ]);
  }

  static Song? get _lastSong {
    final current = QueueControl.instance.state.current;
    final songId = Prefs.songId.get();
    return (songId == null ? null : current.byId.get(songId)) ?? current.songs.firstOrNull;
  }

  static Song? _resolveSong(int sourceId) {
    // Prefer the saved occurrence when a song appears more than once.
    final saved = _lastSong;
    if (saved?.sourceId == sourceId) return saved;
    return QueueControl.instance.state.current.songs.where((song) => song.sourceId == sourceId).firstOrNull;
  }

  /// Restores the selection after a library refresh without restarting
  /// a song that is still in the queue.
  Future<void> restoreLastSong() async {
    final song = _lastSong;
    if (song != null) {
      await setSong(song, fromBeginningWhenSame: false);
    }
  }

  bool get looping => _player.looping;
  Stream<bool> get loopingStream => _player.loopingStream;

  @override
  Duration get duration => Duration(milliseconds: PlaybackControl.instance.currentSong.duration);

  @override
  Duration get position => _player.position;

  Duration get bufferedPosition => _player.bufferedPosition;

  @override
  bool get playing => _player.playing;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  ProcessingState get processingState => _player.processingState;

  Stream<ProcessingState> get processingStateStream => _player.processingStateStream;

  double get speed => _player.speed;

  Future<void> _showPlaybackError() async {
    final context = AppRouter.instance.navigatorKey.currentContext;
    final l10n = context != null ? getl10n(context) : staticl10n;
    await ShowFunctions.instance.showToast(msg: l10n.playbackError);
  }

  Future<void> setLoopMode(LoopMode mode) async {
    if (mode == LoopMode.all) {
      mode = LoopMode.off;
    }
    await _player.setLoopMode(mode);
    await Prefs.loopMode.set(looping);
  }

  /// Switches the [looping].
  Future<void> switchLooping() async {
    return setLoopMode(looping ? LoopMode.off : LoopMode.one);
  }

  /// Prepare the [song] to be played.
  /// The song position is set to 0.
  ///
  /// Calling this function with the same song will just seek to the
  /// beginning. To disable this [fromBeginningWhenSame] can be set to false.
  Future<void> setSong(Song? song, {bool fromBeginningWhenSame = true}) async {
    song ??= ContentControl.instance.state.allSongs.songs[0];
    final previousCurrentSong = PlaybackControl.instance.currentSongNullable;
    PlaybackControl.instance.changeSong(song);
    if (previousCurrentSong == PlaybackControl.instance.currentSong) {
      if (fromBeginningWhenSame) {
        await _player.seek(Duration.zero);
      }
      return;
    }
    await _prepareSong(song);
  }

  Future<void> _prepareSong(Song song) async {
    switch (await _player.setSong(song)) {
      case SetSongSuccess():
      case SetSongDeferred():
      case SetSongInterrupted():
        return;
      case SetSongUnavailable():
        await _showPlaybackError();
        await playNext(song: song);
        ContentControl.instance.state.allSongs.remove(song);
        await ContentControl.instance.refetch(ContentType.song);
        return;
      case SetSongFailure(:final error, :final stackTrace):
        await reportErrorToFirebase(error, stackTrace, reason: 'preparing a song for playback');
        await _showPlaybackError();
        await playNext(song: song);
        return;
    }
  }

  @override
  Future<void> seek(Duration position) {
    return _player.seek(position);
  }

  @override
  Future<void> play() async {
    switch (await _player.play()) {
      case PlaySuccess():
      case PlayInterrupted():
        return;
      case PlayFailure(:final error, :final stackTrace):
        await reportErrorToFirebase(error, stackTrace, reason: 'starting playback');
        await _showPlaybackError();
        return;
    }
  }

  @override
  Future<void> pause() {
    return _player.pause();
  }

  Future<void> stop() {
    return _player.stop();
  }

  Future<void> setSpeed(double speed) {
    return _player.setSpeed(speed);
  }

  Future<void> playPause() {
    return playing ? pause() : play();
  }

  /// Plays the song after current, or if specified, then after [song].
  Future<void> playNext({Song? song}) async {
    song = QueueControl.instance.state.current.getNext(
      song ?? PlaybackControl.instance.currentSong,
    );
    if (song != null) {
      await setSong(song);
      await play();
    } else {
      final songs = ContentControl.instance.state.allSongs.songs;
      if (songs.isNotEmpty) {
        song = songs[0];
        await setSong(song);
        await play();
      }
    }
  }

  /// Plays the song before current, or if specified, then before [song].
  Future<void> playPrev({Song? song}) async {
    song = QueueControl.instance.state.current.getPrev(
      song ?? PlaybackControl.instance.currentSong,
    );
    if (song != null) {
      await setSong(song);
      await play();
    } else {
      final songs = ContentControl.instance.state.allSongs.songs;
      if (songs.isNotEmpty) {
        song = songs[0];
        await setSong(song);
        await play();
      }
    }
  }
}

/// AudioHandler implementation for `audio_service`.
@visibleForTesting
class AudioHandler extends BaseAudioHandler with SeekHandler, WidgetsBindingObserver {
  @visibleForTesting
  static const loopOn = 'loop_on';
  @visibleForTesting
  static const loopOff = 'loop_off';

  AudioHandler(PlayerManager player) {
    _init(player);
  }

  bool _disposed = false;
  @visibleForTesting
  bool running = false;
  late PlayerManager player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _init(PlayerManager player) {
    _disposed = false;
    this.player = player;
    WidgetsBinding.instance.addObserver(this);

    DateTime? lastEvent;
    _subscriptions.addAll([
      player.positionStream.listen((event) {
        final now = clock.now();
        if (lastEvent == null || now.difference(lastEvent!) > const Duration(milliseconds: 1000)) {
          lastEvent = now;
          _setState();
        }
      }),
      player.playingStream.listen((playing) {
        _setState();
        lastEvent = clock.now();
        if (playing) {
          running = true;
        }
      }),
      player.loopingStream.listen((event) => _setState()),
      PlaybackControl.instance.onSongChange.listen((song) {
        mediaItem.add(song.toMediaItem());
        _setState();
      }),
      QueueControl.instance.onQueueChanged.listen((_) {
        queue.add(
          QueueControl.instance.state.current.songs.map((el) => el.toMediaItem()).toList(),
        );
        _setState();
      }),
    ]);
  }

  Future<void> _reinitialize(PlayerManager player) async {
    await _cancelSubscriptions();
    WidgetsBinding.instance.removeObserver(this);
    _init(player);
  }

  Future<void> _cancelSubscriptions() async {
    final subscriptions = List<StreamSubscription<dynamic>>.of(_subscriptions);
    _subscriptions.clear();
    await Future.wait(subscriptions.map((subscription) => subscription.cancel()));
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _cancelSubscriptions();
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  Future<void> prepare() {
    return player.setSong(PlaybackControl.instance.currentSong);
  }

  @override
  Future<void> prepareFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    parentProvider.handleMediaItemChange();
    final song = ContentControl.instance.state.allSongs.byId.get(int.parse(mediaId));
    if (song != null) {
      await player.setSong(song);
    }
  }

  @override
  Future<void> prepareFromSearch(String query, [Map<String, dynamic>? extras]) async {
    final songs = ContentControl.instance.search(query, contentType: ContentType.song);
    if (songs.isNotEmpty) {
      QueueControl.instance.setSearchedQueue(query, songs);
      await player.setSong(ContentControl.instance.state.allSongs.byId.get(songs[0].id));
    }
  }

  @override
  Future<void> prepareFromUri(Uri uri, [Map<String, dynamic>? extras]) {
    // TODO: implement prepareFromUri
    throw UnimplementedError();
  }

  @override
  Future<void> play() {
    return player.play();
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    parentProvider.handleMediaItemChange();
    final song = ContentControl.instance.state.allSongs.byId.get(int.parse(mediaId));
    if (song != null) {
      await player.setSong(song);
      await player.play();
    }
  }

  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async {
    final songs = ContentControl.instance.search(query, contentType: ContentType.song);
    if (songs.isNotEmpty) {
      QueueControl.instance.setSearchedQueue(query, songs);
      await player.setSong(ContentControl.instance.state.allSongs.byId.get(songs[0].id));
      await player.play();
    }
  }

  @override
  Future<void> playFromUri(Uri uri, [Map<String, dynamic>? extras]) {
    // TODO: implement playFromUri
    throw UnimplementedError();
  }

  @override
  Future<void> playMediaItem(MediaItem mediaItem) async {
    final song = ContentControl.instance.state.allSongs.byId.get(int.parse(mediaItem.id));
    if (song != null) {
      await player.setSong(song);
      await player.play();
    }
  }

  @override
  Future<void> pause() => player.pause();

  Timer? hookTimer;
  int hookPressedCount = 0;

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    switch (button) {
      case MediaButton.media:
        hookPressedCount += 1;
        hookTimer ??= Timer(const Duration(milliseconds: 600), () {
          switch (hookPressedCount) {
            case 1:
              player.playPause();
              break;
            case 2:
              player.playNext();
              break;
            case 3:
            default:
              player.playPrev();
              break;
          }
          hookPressedCount = 0;
          hookTimer = null;
        });
        break;
      case MediaButton.next:
        await skipToNext();
        break;
      case MediaButton.previous:
        await skipToPrevious();
        break;
    }
  }

  @override
  Future<void> stop() async {
    running = false;
    if (!_disposed) {
      await player.stop();
    }
    await super.stop();
  }

  @override
  Future<void> addQueueItem(MediaItem mediaItem) async {
    final song = ContentControl.instance.state.allSongs.byId.get(int.parse(mediaItem.id));
    if (song != null) {
      QueueControl.instance.addToQueue([song]);
    }
  }

  @override
  Future<void> addQueueItems(List<MediaItem> mediaItems) async {
    final songs = mediaItems.map((mediaItem) {
      return ContentControl.instance.state.allSongs.byId.get(int.parse(mediaItem.id))!;
    });
    if (songs.isNotEmpty) {
      QueueControl.instance.addToQueue(songs.toList());
    }
  }

  @override
  Future<void> insertQueueItem(int index, MediaItem mediaItem) async {
    final song = ContentControl.instance.state.allSongs.byId.get(int.parse(mediaItem.id));
    if (song != null) {
      QueueControl.instance.insertToQueue(index, [song]);
    }
  }

  @override
  Future<void> updateQueue(List<MediaItem> queue) async {
    if (queue.isNotEmpty) {
      final songs = queue.map((el) {
        return ContentControl.instance.state.allSongs.byId.get(int.parse(el.id))!;
      }).toList();
      QueueControl.instance.setQueue(
        type: QueueType.arbitrary,
        shuffled: false,
        songs: songs,
      );
      if (!songs.contains(PlaybackControl.instance.currentSong)) {
        await PlayerManager.instance.setSong(songs[0]);
      }
    }
  }

  @override
  Future<void> updateMediaItem(MediaItem mediaItem) {
    // TODO: implement updateMediaItem
    throw UnimplementedError();
  }

  @override
  Future<void> removeQueueItem(MediaItem mediaItem) async {
    QueueControl.instance.removeFromQueue(
      ContentControl.instance.state.allSongs.byId.get(int.parse(mediaItem.id))!,
    );
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    QueueControl.instance.removeFromQueueAt(index);
  }

  @override
  Future<void> skipToPrevious() {
    return player.playPrev();
  }

  @override
  Future<void> skipToNext() {
    return player.playNext();
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final queue = QueueControl.instance.state.current;
    if (index >= 0 && index < queue.length) {
      await player.setSong(queue.songs[index]);
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    await player.seek(position);
    _setState();
  }

  @override
  Future<void> setRating(Rating rating, [Map<String, dynamic>? extras]) {
    // TODO: implement setRating
    throw UnimplementedError();
  }

  @override
  Future<void> setCaptioningEnabled(bool enabled) {
    // TODO: implement setCaptioningEnabled
    throw UnimplementedError();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) {
    if (repeatMode == AudioServiceRepeatMode.one) {
      return player.setLoopMode(LoopMode.one);
    } else {
      return player.setLoopMode(LoopMode.all);
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    QueueControl.instance.setQueue(
      shuffled: shuffleMode == AudioServiceShuffleMode.all || shuffleMode == AudioServiceShuffleMode.group,
    );
  }

  @override
  Future<void> setSpeed(double speed) {
    return player.setSpeed(speed);
  }

  final parentProvider = _BrowserParentProvider();

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    return parentProvider.handleGetChildren(parentMediaId);
  }

  @override
  ValueStream<Map<String, dynamic>> subscribeToChildren(String parentMediaId) {
    super.subscribeToChildren(parentMediaId);
    switch (parentMediaId) {
      case AudioService.recentRootId:
        return QueueControl.instance.onQueueChanged.map<Map<String, dynamic>>((_) => {}).shareValue();
      default: // I have a single event stream for all updates of the library
        return ContentControl.instance.onContentChange.map<Map<String, dynamic>>((_) => {}).shareValue();
    }
  }

  @override
  Future<MediaItem> getMediaItem(String mediaId) async {
    return ContentControl.instance.state.allSongs.byId.get(int.parse(mediaId))!.toMediaItem();
  }

  @override
  Future<List<MediaItem>> search(String query, [Map<String, dynamic>? extras]) async {
    return ContentControl.instance
        .search(query, contentType: ContentType.song)
        .map((song) => song.toMediaItem())
        .toList();
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) {
    switch (name) {
      case loopOn:
      case loopOff:
        return player.switchLooping();
      default:
        throw UnimplementedError();
    }
  }

  @override
  Future<void> didChangeLocales(List<Locale>? locales) async {
    mediaItem.add(PlaybackControl.instance.currentSong.toMediaItem());
    queue.add(QueueControl.instance.state.current.songs.map((el) => el.toMediaItem()).toList());
  }

  /// Broadcasts the current state to all clients.
  void _setState() {
    if (_disposed) {
      return;
    }
    final playing = player.playing;
    final l10n = staticl10n;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          if (player.looping)
            MediaControl.custom(
              androidIcon: 'drawable/round_loop_one',
              label: l10n.loopOn,
              name: loopOn,
            )
          else
            MediaControl.custom(
              androidIcon: 'drawable/round_loop',
              label: l10n.loopOff,
              name: loopOff,
            ),
          MediaControl(
            androidIcon: 'drawable/round_skip_previous',
            label: l10n.previous,
            action: MediaAction.skipToPrevious,
          ),
          if (playing)
            MediaControl(
              androidIcon: 'drawable/round_pause',
              label: l10n.pause,
              action: MediaAction.pause,
            )
          else
            MediaControl(
              androidIcon: 'drawable/round_play_arrow',
              label: l10n.play,
              action: MediaAction.play,
            ),
          MediaControl(
            androidIcon: 'drawable/round_skip_next',
            label: l10n.next,
            action: MediaAction.skipToNext,
          ),
          MediaControl(
            androidIcon: 'drawable/round_stop',
            label: l10n.stop,
            action: MediaAction.stop,
          ),
        ],
        systemActions: const {
          MediaAction.stop,
          MediaAction.pause,
          MediaAction.play,
          MediaAction.rewind,
          MediaAction.skipToPrevious,
          MediaAction.skipToNext,
          MediaAction.fastForward,
          // MediaAction.setRating,
          MediaAction.seek,
          MediaAction.playPause,
          MediaAction.playFromMediaId,
          MediaAction.playFromSearch,
          MediaAction.skipToQueueItem,
          // MediaAction.playFromUri,
          MediaAction.prepare,
          MediaAction.prepareFromMediaId,
          MediaAction.prepareFromSearch,
          // MediaAction.prepareFromUri,
          MediaAction.setRepeatMode,
          // MediaAction.unused_1,
          // MediaAction.unused_2,
          MediaAction.setShuffleMode,
          MediaAction.seekBackward,
          MediaAction.seekForward,
        },
        androidCompactActionIndices: const [1, 2, 3],
        repeatMode: player.looping ? AudioServiceRepeatMode.one : AudioServiceRepeatMode.all,
        shuffleMode: QueueControl.instance.state.shuffled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
        processingState: switch (player.processingState) {
          // Treat `idle` like `loading` state to avoid making the notification reappear.
          ProcessingState.idle || ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: PlaybackControl.instance.currentSongIndex,
      ),
    );
  }
}

/// Represents the path in browsed library.
///
/// There may be:
/// * nested paths, like [albums] - which can have an [id]
/// * and not nested paths - like [songs], which just displays all songs
class _BrowseParent extends Enum {
  const _BrowseParent(String super.value, {this.id, required this.nested});

  final bool nested;

  /// This property is non-null for entries that have id, for currently only for albums.
  final int? id;
  bool get hasId => id != null;

  /// Shows all other parents.
  static const root = _BrowseParent('root', nested: false);

  /// Path for all songs.
  static const songs = _BrowseParent('songs', nested: false);

  /// Path for all albums.
  static const albums = _BrowseParent('albums', nested: true);

  /// Path for all playlists.
  static const playlists = _BrowseParent('playlists', nested: true);

  /// Path for all artists.
  static const artists = _BrowseParent('artists', nested: true);

  _BrowseParent withId(int id) {
    assert(nested, "This parent cannot have and id, because it's not nested");
    return _BrowseParent(value, id: id, nested: false);
  }
}

class _BrowserParentProvider {
  /// Current parent.
  _BrowseParent _parent = _BrowseParent.root;
  _BrowseParent get parent => _parent;

  /// Handles [AudioHandler.getChildren] call.
  List<MediaItem> handleGetChildren(String parentMediaId) {
    final id = int.tryParse(parentMediaId);
    if (id != null) {
      _parent = _parent.withId(id);
    } else {
      switch (parentMediaId) {
        case 'root':
          _parent = _BrowseParent.root;
          break;
        case 'songs':
          _parent = _BrowseParent.songs;
          break;
        case 'albums':
          _parent = _BrowseParent.albums;
          break;
        case 'playlists':
          _parent = _BrowseParent.playlists;
          break;
        case 'artists':
          _parent = _BrowseParent.artists;
          break;
      }
    }

    switch (parentMediaId) {
      case AudioService.recentRootId:
        return QueueControl.instance.state.current.songs.map((song) => song.toMediaItem()).toList();
      case 'root':
        return [
          MediaItem(
            id: _BrowseParent.songs.value,
            album: '',
            title: staticl10n.contents(ContentType.song),
            playable: false,
          ),
          MediaItem(
            id: _BrowseParent.albums.value,
            album: '',
            title: staticl10n.contents(ContentType.album),
            playable: false,
          ),
          MediaItem(
            id: _BrowseParent.playlists.value,
            album: '',
            title: staticl10n.contents(ContentType.playlist),
            playable: false,
          ),
          MediaItem(
            id: _BrowseParent.artists.value,
            album: '',
            title: staticl10n.contents(ContentType.artist),
            playable: false,
          ),
        ];
      case 'songs':
        return ContentControl.instance.getContent(ContentType.song).map((el) => el.toMediaItem()).toList();
      case 'albums':
        return ContentControl.instance.getContent(ContentType.album).map((el) => el.toMediaItem()).toList();
      case 'playlists':
        return ContentControl.instance.getContent(ContentType.playlist).map((el) => el.toMediaItem()).toList();
      case 'artists':
        return ContentControl.instance.getContent(ContentType.artist).map((el) => el.toMediaItem()).toList();
      default:
        if (id == null) {
          throw StateError('');
        }
        switch (_parent.value) {
          case 'albums':
            return ContentControl.instance
                .getContentById(id, ContentType.album)!
                .songs
                .map((song) => song.toMediaItem())
                .toList();
          case 'playlists':
            return ContentControl.instance
                .getContentById(id, ContentType.playlist)!
                .songs
                .map((song) => song.toMediaItem())
                .toList();
          case 'artists':
            return ContentControl.instance
                .getContentById(id, ContentType.artist)!
                .songs
                .map((song) => song.toMediaItem())
                .toList();
          default:
            throw UnimplementedError();
        }
    }
  }

  /// Updates the queue.
  /// Should be called when media item changes.
  void handleMediaItemChange() {
    if (!parent.hasId) {
      QueueControl.instance.resetQueue();
    } else {
      switch (parent.value) {
        case 'albums':
          final album = ContentControl.instance.getContentById(parent.id!, ContentType.album);
          if (album != null) {
            QueueControl.instance.setOriginQueue(origin: album, songs: album.songs);
          }
          break;
        case 'playlists':
          final playlist = ContentControl.instance.getContentById(parent.id!, ContentType.playlist);
          if (playlist != null) {
            QueueControl.instance.setOriginQueue(origin: playlist, songs: playlist.songs);
          }
          break;
        case 'artists':
          final artist = ContentControl.instance.getContentById(parent.id!, ContentType.artist);
          if (artist != null) {
            QueueControl.instance.setOriginQueue(origin: artist, songs: artist.songs);
          }
          break;
        default:
          throw UnimplementedError();
      }
    }
  }
}
