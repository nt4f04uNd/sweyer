import '../../observer/observer.dart';
import '../../test.dart';

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  final saved = songWith(id: 1, duration: 120000);
  // Playify sends signed representations of Apple's UInt64 persistent IDs.
  final active = songWith(id: -9223372036854775807, duration: 120000);
  late PlayifyChannelObserver playify;

  setUp(() {
    registerAppSetup(() async {
      FakeSweyerPluginPlatform.instance.songs = [saved, active];
      playify = PlayifyChannelObserver(TestWidgetsFlutterBinding.instance.defaultBinaryMessenger)
        ..playing = true
        ..songId = active.id
        ..position = 42.5;
      await NFPrefs.initialize();
      await Prefs.songId.set(saved.id);
      await Prefs.songPosition.set(15);
      await Prefs.loopMode.set(true);
    });
  });

  testWidgets('startup follows active Apple Music playback without changing it', (tester) async {
    await tester.runAppTestWithoutUi(() {
      final player = PlayerManager.instance;
      expect(playify.commands, isEmpty);
      expect(playify.listening, isTrue);
      expect(PlaybackControl.instance.currentSong.id, active.id);
      expect(player.playing, isTrue);
      expect(player.position, const Duration(milliseconds: 42500));
      expect(player.looping, isFalse);
      expect(Prefs.songId.get(), active.id);
      expect(Prefs.songPosition.get(), 42);
    });
  }, variant: ios);

  testWidgets('a track change in Apple Music saves the new song and its position together', (tester) async {
    await tester.runAppTestWithoutUi(() async {
      final player = PlayerManager.instance;
      playify
        ..songId = saved.id
        ..position = 3.5
        ..notifyTrackChanged();
      await tester.pump();
      await tester.binding.flushAsyncEvents();

      expect(playify.commands, isEmpty);
      expect(PlaybackControl.instance.currentSong.id, saved.id);
      expect(player.position, const Duration(milliseconds: 3500));
      expect(Prefs.songId.get(), saved.id);
      expect(Prefs.songPosition.get(), 3);
    });
  }, variant: ios);

  testWidgets('a missing position preserves the saved position for the same song', (tester) async {
    registerAppSetup(() {
      playify
        ..songId = saved.id
        ..position = double.nan;
    });
    await tester.runAppTestWithoutUi(() {
      expect(playify.commands, isEmpty);
      expect(Prefs.songPosition.get(), 15);
    });
  }, variant: ios);

  testWidgets('a different song with no position does not inherit the previous position', (tester) async {
    registerAppSetup(() => playify.position = double.nan);
    await tester.runAppTestWithoutUi(() {
      expect(playify.commands, isEmpty);
      expect(Prefs.songId.get(), active.id);
      expect(Prefs.songPosition.get(), 0);
    });
  }, variant: ios);

  testWidgets('startup preserves the saved occurrence of a duplicated song', (tester) async {
    const duplicateId = -1;
    registerAppSetup(() async {
      await Prefs.queueType.set(QueueType.arbitrary);
      await Prefs.songId.set(duplicateId);
      FakeQueueControl.instance.repository
        ..queue = FakeJsonSerializer([
          SerializedQueueItem(id: active.id, duplicationIndex: null, originEntry: null),
          const SerializedQueueItem(id: duplicateId, duplicationIndex: 1, originEntry: null),
        ])
        ..idMap = FakeJsonSerializer({const IdMapKey(id: duplicateId, originEntry: null): active.id});
    });
    await tester.runAppTestWithoutUi(() {
      expect(playify.commands, isEmpty);
      expect(PlaybackControl.instance.currentSong.id, duplicateId);
      expect(PlaybackControl.instance.currentSong.sourceId, active.id);
    });
  }, variant: ios);

  testWidgets('startup restores the saved selection when Apple Music is idle', (tester) async {
    registerAppSetup(() => playify.playing = false);
    await tester.runAppTestWithoutUi(() {
      expect(PlaybackControl.instance.currentSong.id, saved.id);
      expect(playify.methods, ['setQueue', 'setPlaybackTime', 'setRepeatMode']);
      expect(playify.commands.first.arguments['startID'], saved.id.toString());
      expect(playify.commands.first.arguments['startPlaying'], isFalse);
      expect(playify.commands[1].arguments['time'], 15.0);
      expect(playify.commands.last.arguments['mode'], 'one');
    });
  }, variant: ios);

  testWidgets('missing Now Playing metadata keeps the saved selection local until play', (tester) async {
    registerAppSetup(() => playify.songId = null);
    await tester.runAppTestWithoutUi(() async {
      final player = PlayerManager.instance;
      expect(playify.commands, isEmpty);
      expect(PlaybackControl.instance.currentSong.id, saved.id);
      expect(player.playing, isFalse);
      expect(player.position, const Duration(seconds: 15));

      await player.play();
      expect(playify.methods, ['setQueue', 'setPlaybackTime', 'setRepeatMode', 'play']);
      expect(playify.commands.first.arguments['startID'], saved.id.toString());
      expect(playify.commands[1].arguments['time'], 15.0);
      expect(playify.commands[2].arguments['mode'], 'one');
    });
  }, variant: ios);

  testWidgets('a song outside the queue keeps playing until the user plays their selection', (tester) async {
    registerAppSetup(() => playify.songId = 42);
    await tester.runAppTestWithoutUi(() async {
      final player = PlayerManager.instance;
      final toast = ToastChannelObserver(tester);
      await player.setSong(active);
      await player.seek(const Duration(seconds: 8));
      await player.pause();
      expect(playify.commands, isEmpty);

      playify.failSetQueue = true;
      await tester.runAsync(player.play);
      expect(toast.toastMessagesLog, [l10n.playbackError]);
      expect(playify.listening, isFalse);
      expect(player.position, const Duration(seconds: 8));

      playify.failSetQueue = false;
      await player.play();
      expect(playify.listening, isTrue);
      expect(playify.methods, ['setQueue', 'setQueue', 'setPlaybackTime', 'setRepeatMode', 'play']);
      expect(playify.commands[1].arguments['startID'], active.id.toString());
      expect(playify.commands[2].arguments['time'], 8.0);
    });
  }, variant: ios);

  testWidgets('pause cancels a deferred play while the queue is being prepared', (tester) async {
    registerAppSetup(() => playify.songId = 42);
    await tester.runAppTestWithoutUi(() async {
      final player = PlayerManager.instance;
      final request = player.play();
      await player.pause();
      await request;
      expect(playify.methods, ['setQueue']);
    });
  }, variant: ios);

  testWidgets('play after a widget selection uses the new song', (tester) async {
    registerAppSetup(() => playify.songId = 42);
    await tester.runAppTestWithoutUi(() async {
      PlaybackControl.instance.changeSong(active);
      expect(playify.commands, isEmpty);
      await PlayerManager.instance.play();
      expect(playify.commands.first.method, 'setQueue');
      expect(playify.commands.first.arguments['startID'], active.id.toString());
      expect(playify.commands[1].arguments['time'], 0.0);
      expect(playify.commands.last.method, 'play');
    });
  }, variant: ios);
}
