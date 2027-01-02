import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test.dart';

class _QueueTestContent extends ContentControl {
  @override
  final state = ContentState();
}

void main() {
  final songs = List.generate(5, (id) => songWith(id: id));
  late QueueControl control;

  setUp(() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    JustAudioPlatform.instance = MockJustAudio(binding);
    SharedPreferences.setMockInitialValues({});
    NFPrefs.prefs = null;
    await NFPrefs.initialize();
    ContentControl.instance = _QueueTestContent()..state.allSongs.setSongs(songs);
    control = FakeQueueControl();
    QueueControl.instance = control;
    await control.init();
    PlaybackControl.instance = PlaybackControl()
      ..init()
      ..changeSong(songs[0]);
  });

  tearDown(() async {
    await PlayerManager.instanceIfInitialized?.dispose();
    await PlaybackControl.instance.dispose();
    await control.dispose();
  });

  void setShuffledQueue() {
    control.setQueue(
      shuffled: true,
      shuffleFrom: songs,
      songs: [songs[3], songs[0], songs[4], songs[1], songs[2]],
    );
  }

  void expectQueueOrders(List<int> shuffled, List<int> original) {
    expect(control.state.shuffled, isTrue);
    expect(control.state.modified, isTrue);
    expect(control.repository.queueModified.get(), isTrue);
    expect(control.state.current.songs.map((song) => song.id), shuffled);
    control.setQueue(shuffled: false);
    expect(control.state.current.songs.map((song) => song.id), original);
  }

  test('Removing a song keeps shuffle enabled and preserves both queue orders', () {
    setShuffledQueue();
    expect(control.removeFromQueue(songs[1].copyWith()), isTrue);
    expectQueueOrders([3, 0, 4, 2], [0, 2, 3, 4]);
  });

  test('Removing the current song by index selects the next song in shuffle order', () async {
    setShuffledQueue();
    expect(control.removeFromQueueAt(1), songs[0]);
    await PlayerManager.instance.processingStateStream.firstWhere((state) => state == ProcessingState.ready);
    expect(PlaybackControl.instance.currentSong, songs[4]);
    expectQueueOrders([3, 4, 1, 2], [1, 2, 3, 4]);
  });

  test('Removing multiple shuffled indices removes the same songs from the original queue', () {
    setShuffledQueue();
    control.removeAllFromQueueAt([4, 2, 4]);
    expectQueueOrders([3, 0, 1], [0, 1, 3]);
  });

  test('Removing a duplicate keeps the other occurrence in both queue orders', () {
    final playlist = playlistWith(songIds: [0, 1, 0, 2]);
    final entries = playlist.songs;
    control.setOriginQueue(
      origin: playlist,
      songs: entries,
      shuffled: true,
      shuffledSongs: [entries[2], entries[1], entries[0], entries[3]],
    );
    expect(control.removeFromQueue(entries[2]), isTrue);
    expectQueueOrders([1, 0, 2], [0, 1, 2]);
  });

  test('Removing one playlist entry keeps the same song from another playlist playing', () {
    final first = playlistWith(id: 1, songIds: [0]).songs.single;
    final second = playlistWith(id: 2, songIds: [0]).songs.single;
    control.setQueue(
      type: QueueType.allPlaylists,
      shuffled: true,
      shuffleFrom: [first, songs[1], second, songs[2]],
      songs: [second, songs[2], first, songs[1]],
    );
    PlaybackControl.instance.changeSong(first);
    expect(control.removeFromQueue(second), isTrue);
    expect(PlaybackControl.instance.currentSong, same(first));
    expectQueueOrders([2, 0, 1], [0, 1, 2]);
    expect(control.state.current.songs.first.origin, first.origin);
  });

  test('Removing a library song keeps the playing playlist copy with the same ID', () {
    final playlistCopy = playlistWith(songIds: [0]).songs.single;
    control.setQueue(
      type: QueueType.arbitrary,
      shuffled: true,
      shuffleFrom: [songs[0], playlistCopy, songs[1]],
      songs: [playlistCopy, songs[1], songs[0]],
    );
    PlaybackControl.instance.changeSong(playlistCopy);

    expect(control.removeFromQueue(songs[0]), isTrue);
    expect(PlaybackControl.instance.currentSong, same(playlistCopy));
    expect(control.state.current.songs.first, same(playlistCopy));
    control.setQueue(shuffled: false);
    expect(control.state.current.songs.first, same(playlistCopy));
  });

  test('Removing by index matches a null origin in the original queue, even across copies', () {
    final playlistCopy = playlistWith(songIds: [1]).songs.single;
    control.setQueue(
      type: QueueType.allPlaylists,
      shuffled: true,
      shuffleFrom: [playlistCopy, songs[2], songs[1], songs[0]],
      songs: [songs[1].copyWith(), songs[0], playlistCopy.copyWith(), songs[2]],
    );

    control.removeFromQueueAt(0);
    expectQueueOrders([0, 1, 2], [1, 2, 0]);
    expect(control.state.current.songs.first.origin, playlistCopy.origin);
  });

  test('Removing a playlist entry recognises a playing media item without an origin', () async {
    final playlist = playlistWith(songIds: [2, 0, 1]);
    control.setOriginQueue(origin: playlist, songs: playlist.songs);
    // The media browser supplies the library song, while the queue contains the playlist entry.
    PlaybackControl.instance.changeSong(songs[0]);
    control.removeFromQueueAt(1);

    await PlayerManager.instance.processingStateStream.firstWhere((state) => state == ProcessingState.ready);
    expect(PlaybackControl.instance.currentSong, songs[1]);
  });

  test('Invalid indices leave the entire shuffled queue untouched', () {
    setShuffledQueue();
    expect(() => control.removeAllFromQueueAt([-1, 2]), throwsRangeError);
    expect(() => control.removeAllFromQueueAt([0, 1, 2, 3, 5]), throwsRangeError);
    expect(control.state.current.songs.map((song) => song.id), [3, 0, 4, 1, 2]);
    expect(control.state.modified, isFalse);
    control.setQueue(shuffled: false);
    expect(control.state.current.songs, songs);
  });

  test('Removing the last shuffled song resets the queue to all songs', () async {
    control.setQueue(shuffled: true, shuffleFrom: [songs[1]], songs: [songs[1]]);
    PlaybackControl.instance.changeSong(songs[1]);
    expect(control.removeFromQueue(songs[1]), isTrue);
    await PlayerManager.instance.processingStateStream.firstWhere((state) => state == ProcessingState.ready);
    expect(control.state.shuffled, isFalse);
    expect(control.state.modified, isFalse);
    expect(control.state.current.songs, songs);
    expect(PlaybackControl.instance.currentSong, songs.first);
  });

  test('Removing a missing song leaves shuffle order and modification state untouched', () {
    setShuffledQueue();
    expect(control.removeFromQueue(songWith(id: 99)), isFalse);
    expect(control.state.modified, isFalse);
    expect(control.state.shuffled, isTrue);
    expect(control.state.current.songs.map((song) => song.id), [3, 0, 4, 1, 2]);
  });

  test('Removing from an arbitrary queue keeps it unmodified', () {
    control.setQueue(type: QueueType.arbitrary, songs: songs);
    expect(control.removeFromQueue(songs[1]), isTrue);
    expect(control.state.modified, isFalse);
    expect(control.state.current.songs.map((song) => song.id), [0, 2, 3, 4]);
  });

  test('Appending after removal still turns off shuffle and keeps the displayed order', () {
    setShuffledQueue();
    control.removeFromQueue(songs[1]);
    control.addToQueue([songs[1]]);
    expect(control.state.shuffled, isFalse);
    expect(control.state.current.songs.map((song) => song.id), [3, 0, 4, 2, 1]);
  });
}
