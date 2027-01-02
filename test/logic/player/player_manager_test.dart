import 'dart:async';

import 'package:audio_service/audio_service.dart';

import 'package:sweyer/logic/player/player_manager.dart' as sweyer_player_manager;

import '../../test.dart';

void main() {
  setUp(() {
    registerAppSetup(() {
      PlayerManager.handler?.playbackState.add(PlaybackState());
    });
  });

  testWidgets('Player can pause', (tester) async {
    await tester.runAppTestWithoutUi(() async {
      var playFutureCompleted = false;
      unawaited(tester.runAsync(PlayerManager.instance.play).whenComplete(() => playFutureCompleted = true));
      expect(PlayerManager.instance.playing, true);
      await PlayerManager.instance.pause();
      expect(playFutureCompleted, true);
      expect(PlayerManager.instance.playing, false);
    });
  });

  testWidgets('Removing the current song after an external queue update pauses and selects the next song', (
    tester,
  ) async {
    final songs = List.generate(3, (id) => songWith(id: id));
    registerAppSetup(() => FakeSweyerPluginPlatform.instance.songs = songs);

    await tester.runAppTestWithoutUi(() async {
      final playlist = playlistWith(songIds: [1, 2]);
      final entries = playlist.songs;
      QueueControl.instance.setOriginQueue(origin: playlist, songs: entries);
      final player = PlayerManager.instance;
      await tester.runAsync(() => player.setSong(entries.first));
      unawaited(player.play());
      await tester.runAsync(tester.idle);
      final handler = PlayerManager.handler!;
      await handler.updateQueue(songs.map((song) => song.toMediaItem()).toList());
      expect(player.playing, isTrue);

      await tester.runAsync(() => handler.removeQueueItemAt(1));
      expect(player.playing, isFalse);
      expect(PlaybackControl.instance.currentSong, songs[2]);
    });
  });

  testWidgets('An external removal can identify a playlist song by its media ID', (tester) async {
    final songs = [songWith(id: 0), songWith(id: 1)];
    registerAppSetup(() => FakeSweyerPluginPlatform.instance.songs = songs);
    await tester.runAppTestWithoutUi(() async {
      final playlist = playlistWith(songIds: [0, 1]);
      final control = QueueControl.instance;
      control.setOriginQueue(origin: playlist, songs: playlist.songs);

      await PlayerManager.handler!.removeQueueItem(songs[1].toMediaItem());
      expect(control.state.current.songs, [songs[0]]);
    });
  });

  group('Player notification', () {
    testWidgets('Is updated when playing', (tester) async {
      await tester.runAppTestWithoutUi(() async {
        unawaited(PlayerManager.instance.play());
        await tester.runAsync(tester.idle);
        final playbackState = PlayerManager.handler!.playbackState.value;
        expect(playbackState.playing, true);
        expect(playbackState.processingState, AudioProcessingState.ready);
        expect(
          playbackState.controls.map((control) => control.toString()),
          [
            MediaControl.custom(
              androidIcon: 'drawable/round_loop',
              label: l10n.loopOff,
              name: sweyer_player_manager.AudioHandler.loopOff,
            ),
            MediaControl(
              androidIcon: 'drawable/round_skip_previous',
              label: l10n.previous,
              action: MediaAction.skipToPrevious,
            ),
            MediaControl(androidIcon: 'drawable/round_pause', label: l10n.pause, action: MediaAction.pause),
            MediaControl(androidIcon: 'drawable/round_skip_next', label: l10n.next, action: MediaAction.skipToNext),
            MediaControl(androidIcon: 'drawable/round_stop', label: l10n.stop, action: MediaAction.stop),
          ].map((control) => control.toString()),
        );
      });
    });

    testWidgets('Is updated when paused', (tester) async {
      await tester.runAppTestWithoutUi(() async {
        unawaited(PlayerManager.instance.play());
        await tester.pump();
        await tester.runAsync(PlayerManager.instance.pause);
        await tester.pump();
        final playbackState = PlayerManager.handler!.playbackState.value;
        expect(PlayerManager.instance.playing, false);
        expect(playbackState.playing, false);
        expect(playbackState.processingState, AudioProcessingState.ready);
        expect(
          playbackState.controls.map((control) => control.toString()),
          [
            MediaControl.custom(
              androidIcon: 'drawable/round_loop',
              label: l10n.loopOff,
              name: sweyer_player_manager.AudioHandler.loopOff,
            ),
            MediaControl(
              androidIcon: 'drawable/round_skip_previous',
              label: l10n.previous,
              action: MediaAction.skipToPrevious,
            ),
            MediaControl(androidIcon: 'drawable/round_play_arrow', label: l10n.play, action: MediaAction.play),
            MediaControl(androidIcon: 'drawable/round_skip_next', label: l10n.next, action: MediaAction.skipToNext),
            MediaControl(androidIcon: 'drawable/round_stop', label: l10n.stop, action: MediaAction.stop),
          ].map((control) => control.toString()),
        );
      });
    });

    testWidgets('Is updated when stopped', (tester) async {
      await tester.runAppTestWithoutUi(() async {
        unawaited(PlayerManager.instance.play());
        await tester.pump();
        await tester.runAsync(PlayerManager.handler!.stop);
        await tester.pump();
        final playbackState = PlayerManager.handler!.playbackState.value;
        expect(playbackState.playing, false);
        expect(playbackState.processingState, AudioProcessingState.idle);
        expect(
          playbackState.controls.map((control) => control.toString()),
          [
            MediaControl.custom(
              androidIcon: 'drawable/round_loop',
              label: l10n.loopOff,
              name: sweyer_player_manager.AudioHandler.loopOff,
            ),
            MediaControl(
              androidIcon: 'drawable/round_skip_previous',
              label: l10n.previous,
              action: MediaAction.skipToPrevious,
            ),
            MediaControl(androidIcon: 'drawable/round_play_arrow', label: l10n.play, action: MediaAction.play),
            MediaControl(androidIcon: 'drawable/round_skip_next', label: l10n.next, action: MediaAction.skipToNext),
            MediaControl(androidIcon: 'drawable/round_stop', label: l10n.stop, action: MediaAction.stop),
          ].map((control) => control.toString()),
        );
      });
    });
  });
}
