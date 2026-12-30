import 'package:flutter/services.dart';
import 'package:playify/playify.dart' as playify;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sweyer/logic/player/apple_music_player.dart';

import '../../test.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final saved = songWith(id: 1, duration: 120000);
  // Playify sends signed representations of Apple's UInt64 persistent IDs.
  final active = songWith(id: -9223372036854775807, duration: 120000);
  late AppleMusicPlayer player;
  late PlayerManager manager;
  late List<MethodCall> commands;
  late bool playing;
  int? nowPlayingId;
  late bool failSetQueue;
  late bool listening;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SharedPreferences.setMockInitialValues({});
    NFPrefs.prefs = null;
    await NFPrefs.initialize();
    await Prefs.songId.set(saved.id);
    await Prefs.songPosition.set(15);
    await Prefs.loopMode.set(true);
    PlaybackControl.instance = PlaybackControl()..init();
    QueueControl.instance = FakeQueueControl()..setQueue(songs: [saved, active], emitChangeEvent: false, save: false);

    commands = [];
    playing = true;
    nowPlayingId = active.id;
    failSetQueue = false;
    listening = false;
    messenger.setMockMethodCallHandler(const MethodChannel('com.kaya.playify/playify_status'), (call) async {
      listening = call.method == 'listen';
      return null;
    });
    messenger.setMockMethodCallHandler(playify.Playify.playerChannel, (call) async {
      switch (call.method) {
        case 'isPlaying':
          return playing;
        case 'nowPlaying':
          if (nowPlayingId == null) {
            throw PlatformException(code: 'songError');
          }
          return {
            'songID': nowPlayingId.toString(),
            'artist': 'Artist',
            'albumTitle': 'Album',
            'playbackDuration': 120.0,
            'trackNumber': 1,
            'discNumber': 1,
            'dateAdded': 0,
            'playCount': 0,
          };
        case 'getPlaybackTime':
          return 42.5;
        case 'getRepeatMode':
          return 'none';
        default:
          commands.add(call);
          if (failSetQueue && call.method == 'setQueue') {
            throw PlatformException(code: 'songError');
          }
          return null;
      }
    });
    player = AppleMusicPlayer(currentSongDuration: () => const Duration(minutes: 2));
    manager = PlayerManager.withPlayer(player);
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await manager.dispose();
    await PlaybackControl.instance.dispose();
    messenger.setMockMethodCallHandler(playify.Playify.playerChannel, null);
    messenger.setMockMethodCallHandler(const MethodChannel('com.kaya.playify/playify_status'), null);
  });

  test('startup follows active Apple Music playback without replacing the queue, seeking or setting repeat', () async {
    await manager.init();

    expect(commands, isEmpty);
    expect(PlaybackControl.instance.currentSong, same(active));
    expect(listening, isTrue);
    expect(manager.playing, isTrue);
    expect(
      await manager.positionStream.firstWhere((position) => position > Duration.zero),
      const Duration(milliseconds: 42500),
    );
    expect(manager.looping, isFalse);
  });

  test('startup preserves the saved occurrence of a duplicated song', () async {
    final duplicate = songWith(id: -1);
    QueueControl.instance.state.idMap[const IdMapKey(id: -1, originEntry: null)] = active.id;
    QueueControl.instance.state.current.add(duplicate);
    await Prefs.songId.set(duplicate.id);
    await manager.init();

    expect(commands, isEmpty);
    expect(PlaybackControl.instance.currentSong.id, duplicate.id);
    expect(PlaybackControl.instance.currentSong.sourceId, active.id);
  });

  test('startup restores the saved song, position and repeat mode when Apple Music is idle', () async {
    playing = false;
    await manager.init();

    expect(PlaybackControl.instance.currentSong, same(saved));
    expect(commands.map((call) => call.method), ['setQueue', 'setPlaybackTime', 'setRepeatMode']);
    expect(commands.first.arguments['startID'], '1');
    expect(commands.first.arguments['startPlaying'], isFalse);
    expect(commands[1].arguments['time'], 15.0);
    expect(commands.last.arguments['mode'], 'one');
  });

  test('unavailable Now Playing metadata does not interrupt Apple Music or lose the saved song', () async {
    nowPlayingId = null;
    await manager.init();

    expect(commands, isEmpty);
    expect(PlaybackControl.instance.currentSong, same(saved));
    expect(manager.playing, isFalse);
    expect(manager.position, const Duration(seconds: 15));

    await manager.play();
    expect(commands.map((call) => call.method), ['setQueue', 'setPlaybackTime', 'setRepeatMode', 'play']);
    expect(commands.first.arguments['startID'], '1');
    expect(commands[1].arguments['time'], 15.0);
    expect(commands[2].arguments['mode'], 'one');
  });

  test('a song outside the queue keeps playing until the user plays their selection', () async {
    nowPlayingId = 42;
    await manager.init();
    await manager.setSong(active);
    await manager.seek(const Duration(seconds: 8));
    await manager.pause();
    expect(commands, isEmpty);

    failSetQueue = true;
    expect(await player.play(), isA<PlayFailure>());
    expect(listening, isFalse);
    expect(manager.position, const Duration(seconds: 8));

    failSetQueue = false;
    await manager.play();
    expect(listening, isTrue);
    expect(commands.map((call) => call.method), ['setQueue', 'setQueue', 'setPlaybackTime', 'setRepeatMode', 'play']);
    expect(commands[1].arguments['startID'], active.id.toString());
    expect(commands[2].arguments['time'], 8.0);
  });
}
