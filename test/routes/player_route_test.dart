import 'package:back_button_interceptor/back_button_interceptor.dart';
import 'package:material_ui/material_ui.dart';

import '../observer/app_widget.dart';
import '../test.dart';

void main() {
  testWidgets('can expand/collapse by tapping the button', (WidgetTester tester) async {
    await tester.runAppTest(() async {
      // Expand the route
      await tester.expandPlayerRoute();

      // Tap collapse button
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      await tester.pumpAndSettle();
      expect(playerRouteController.value, 0.0);
    });
  });

  testWidgets('can expand/collapse by flinging', (WidgetTester tester) async {
    await tester.runAppTest(() async {
      // Expand the route with fling
      await tester.fling(find.byType(TrackPanel), const Offset(0.0, -400.0), 1000.0);
      await tester.pumpAndSettle();
      expect(playerRouteController.value, 1.0);

      // Fling to collapse
      await tester.flingFrom(Offset.zero, const Offset(0.0, 400.0), 1000.0);
      await tester.pumpAndSettle();
      expect(playerRouteController.value, 0.0);
    });
  });

  group('queue screen', () {
    testWidgets('the player uses the library tab spacing and splash when pressing a tab', (tester) async {
      await tester.runAppTest(() async {
        final library = find.descendant(of: find.byType(TabsRoute), matching: find.byType(TabBar));
        final libraryBar = tester.widget<TabBar>(library);
        final height = tester.getSize(library).height;
        final splash = Theme.of(tester.element(library)).splashFactory;

        await tester.expandPlayerRoute();
        final player = find.descendant(of: find.byType(PlayerRoute), matching: find.byType(TabBar));
        final playerBar = tester.widget<TabBar>(player);
        expect(tester.getSize(player).height, height);
        expect(playerBar.labelPadding, libraryBar.labelPadding);
        expect(playerBar.indicatorPadding, libraryBar.indicatorPadding);
        expect(playerBar.splashBorderRadius, libraryBar.splashBorderRadius);
        expect(Theme.of(tester.element(player)).splashFactory, same(splash));

        final press = await tester.startGesture(tester.getCenter(find.byIcon(Icons.playlist_play_rounded)));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(TrackShowcase), findsOneWidget);
        await press.up();
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsOneWidget);
      });
    });

    testWidgets('tabs change the content while the playback controls stay in place', (tester) async {
      await tester.runAppTest(() async {
        await tester.expandPlayerRoute();
        final seekbar = find.byType(Seekbar);
        final nextButton = find.byIcon(Icons.skip_next_rounded);
        final seekRect = tester.getRect(seekbar);
        final buttonRect = tester.getRect(nextButton);
        final bar = find.descendant(of: find.byType(PlayerRoute), matching: find.byType(TabBar));

        void expectPlayerTabs() {
          expect(bar, findsOneWidget);
          for (final item in [
            find.byIcon(Icons.graphic_eq_rounded),
            find.byIcon(Icons.playlist_play_rounded),
            find.text(l10n.playerTab),
            find.text(l10n.queueTab),
          ]) {
            expect(find.descendant(of: bar, matching: item).hitTestable(), findsOneWidget);
          }
        }

        expectPlayerTabs();
        expect(tester.getBottomLeft(find.text(l10n.queueTab)).dy, lessThan(seekRect.top));
        await tester.tap(find.text(l10n.queueTab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.widget<TabBar>(bar).controller!.animation!.value, inExclusiveRange(0.0, 1.0));
        expectPlayerTabs();
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsOneWidget);
        expectPlayerTabs();
        expect(find.descendant(of: find.byType(PlayerRoute), matching: find.byType(ShaderMask)), findsNothing);
        expect(tester.getRect(seekbar), seekRect);
        expect(tester.getRect(nextButton), buttonRect);
        await tester.tap(find.byType(LoopButton));
        expect(PlayerManager.instance.looping, isTrue);
        await tester.tap(find.text(l10n.playerTab));
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsNothing);
        expect(find.byType(TrackShowcase), findsOneWidget);
        expect(tester.getRect(seekbar), seekRect);
      });
    });

    testWidgets('reopening a collapsed queue starts on Player', (tester) async {
      await tester.runAppTest(() async {
        await tester.openPlayerQueueScreen();
        await BackButtonInterceptor.popRoute();
        await tester.pumpAndSettle();
        expect(playerRouteController.value, 0);
        await tester.expandPlayerRoute();
        expect(find.byType(TrackShowcase), findsOneWidget);
        expect(find.text(l10n.upNext), findsNothing);
        await tester.tap(find.text(l10n.queueTab));
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsOneWidget);
      });
    });

    testWidgets('dragging the seek bar does not switch tabs', (tester) async {
      registerAppSetup(() {
        FakeSweyerPluginPlatform.instance.songs = [songWith(duration: 120000)];
      });
      await tester.runAppTest(() async {
        await tester.expandPlayerRoute();
        final slider = find.byType(Slider);
        await tester.drag(slider, const Offset(-80, 0));
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsNothing);
        final position = tester.widget<Slider>(slider).value;
        expect(position, greaterThan(0));
        await tester.tap(find.text(l10n.queueTab));
        await tester.pumpAndSettle();
        await tester.drag(slider, const Offset(80, 0));
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsOneWidget);
        expect(tester.widget<Slider>(slider).value, greaterThan(position));
      });
    });

    testWidgets('the player keeps its bottom gap above gesture and button navigation', (tester) async {
      await tester.runAppTest(() async {
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        await tester.expandPlayerRoute();

        for (final inset in [0.0, 16.0, 48.0]) {
          final padding = FakeViewPadding(bottom: inset * tester.view.devicePixelRatio);
          tester.view.viewPadding = padding;
          tester.view.padding = padding;
          await tester.pumpAndSettle();
          for (final label in [l10n.queueTab, l10n.playerTab]) {
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            final play = find.byType(AnimatedPlayPauseButton).hitTestable();
            expect(kScreenHeight - inset - tester.getBottomLeft(play).dy, closeTo(20.0, 0.1));
          }
        }
      });
    });

    testWidgets('the last song clears both panels with system navigation buttons', (tester) async {
      registerAppSetup(() {
        FakeSweyerPluginPlatform.instance.songs = List.generate(24, (i) => songWith(id: i, title: 'Track $i'));
      });
      await tester.runAppTest(() async {
        final padding = FakeViewPadding(bottom: 48.0 * tester.view.devicePixelRatio);
        tester.view.viewPadding = padding;
        tester.view.padding = padding;
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        await tester.openPlayerQueueScreen();
        final player = find.byType(PlayerRoute);
        final last = find.descendant(of: player, matching: find.byType(SongTile)).last;
        final tabs = find.descendant(of: player, matching: find.byType(TabBar));
        await tester.dragFrom(const Offset(150, 470), const Offset(0, -1800));
        await tester.pumpAndSettle();
        expect(tester.widget<SongTile>(last).song.id, QueueControl.instance.state.current.songs.last.id);
        final fade = find.descendant(of: player, matching: find.byType(ShaderMask));
        expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(tester.getTopLeft(fade).dy));
        expect(tester.getBottomLeft(fade).dy, closeTo(tester.getTopLeft(tabs).dy, 0.1));
        await tester.longPress(last);
        await tester.pumpAndSettle();
        final actions = find.byType(SelectionActionsBar);
        expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(tester.getTopLeft(actions).dy));
        final close = find.descendant(of: actions, matching: find.byIcon(Icons.close_rounded));
        expect(tester.getBottomLeft(close).dy, lessThan(kScreenHeight - 48.0));
      });
    });

    testWidgets('selection slides the controls in and out without accepting stray taps', (tester) async {
      await tester.runAppTest(() async {
        await tester.openPlayerQueueScreen();
        final player = find.byType(PlayerRoute);
        final tabBar = find.descendant(of: player, matching: find.byType(TabBar));
        final song = find.descendant(of: player, matching: find.byType(SongTile)).first;
        final actions = find.byType(SelectionActionsBar);
        final initialTop = tester.getTopLeft(tabBar).dy;
        final half = kSelectionDuration ~/ 2;

        await tester.longPress(song);
        await tester.pump();
        await tester.pump(half);
        final enteringTop = tester.getTopLeft(tabBar).dy;
        final enteringActions = tester.getTopLeft(actions).dy;
        expect(enteringTop, greaterThan(initialTop));
        expect(enteringTop, lessThan(enteringActions));
        expect(enteringActions, lessThan(kScreenHeight));
        expect(find.text(l10n.playerTab).hitTestable(), findsNothing);

        await tester.pumpAndSettle();
        expect(tabBar, findsNothing);
        final selectedTop = tester.getTopLeft(actions).dy;
        expect(enteringActions, greaterThan(selectedTop));

        await tester.tap(find.descendant(of: actions, matching: find.byIcon(Icons.close_rounded)));
        await tester.pump();
        await tester.pump(half);
        expect(tester.getTopLeft(tabBar).dy, inExclusiveRange(initialTop, selectedTop));
        expect(tester.getTopLeft(actions).dy, inExclusiveRange(selectedTop, kScreenHeight));
        expect(find.text(l10n.playerTab).hitTestable(), findsNothing);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(tabBar).dy, initialTop);
        expect(find.text(l10n.playerTab).hitTestable(), findsOneWidget);
      });
    });

    testWidgets('selection replaces the controls and disables tab swipes until dismissed', (tester) async {
      await tester.runAppTest(() async {
        await tester.openPlayerQueueScreen();
        final song = find.descendant(of: find.byType(PlayerRoute), matching: find.byType(SongTile)).first;
        await tester.longPress(song);
        await tester.pumpAndSettle();
        expect(find.byType(SelectionActionsBar), findsOneWidget);
        expect(find.text(l10n.playerTab), findsNothing);
        expect(find.byType(Seekbar), findsNothing);
        await tester.flingFrom(const Offset(10, 200), const Offset(250, 0), 1000);
        await tester.pumpAndSettle();
        expect(find.byType(TrackShowcase), findsNothing);
        await tester.tap(
          find.descendant(of: find.byType(SelectionActionsBar), matching: find.byIcon(Icons.close_rounded)),
        );
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsOneWidget);
        expect(find.byType(Seekbar), findsOneWidget);
        await tester.flingFrom(const Offset(10, 200), const Offset(250, 0), 1000);
        await tester.pumpAndSettle();
        expect(find.byType(TrackShowcase), findsOneWidget);
      });
    });

    testWidgets('queue keeps its scroll position until the active tab is tapped again', (tester) async {
      registerAppSetup(() {
        FakeSweyerPluginPlatform.instance.songs = List.generate(30, (i) => songWith(id: i, title: 'Track $i'));
      });
      await tester.runAppTest(() async {
        await tester.openPlayerQueueScreen();
        final current = find
            .descendant(
              of: find.byType(PlayerRoute),
              matching: find.text(PlaybackControl.instance.currentSong.title),
            )
            .hitTestable();
        expect(current, findsOneWidget);
        await tester.dragFrom(const Offset(120, 580), const Offset(0, -350));
        await tester.pumpAndSettle();
        expect(current, findsNothing);
        for (final label in [l10n.playerTab, l10n.queueTab]) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
        expect(current, findsNothing);
        await tester.tap(find.text(l10n.queueTab));
        await tester.pumpAndSettle();
        expect(current, findsOneWidget);
      });
    });

    testWidgets('the player fits on a small screen with large text', (tester) async {
      await tester.runAppTest(() async {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.expandPlayerRoute();
        expect(find.text(l10n.queueTab).hitTestable(), findsOneWidget);
        expect(find.byIcon(Icons.skip_next_rounded).hitTestable(), findsOneWidget);
        await tester.tap(find.text(l10n.queueTab));
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsOneWidget);
      });
    });

    testWidgets('can open by swiping to left', (WidgetTester tester) async {
      await tester.runAppTest(() async {
        // Expand the route
        await tester.expandPlayerRoute();

        expect(find.text(l10n.upNext), findsNothing);
        await tester.flingFrom(Offset.zero, const Offset(-400.0, 0.0), 1000.0);
        await tester.pumpAndSettle();
        expect(find.text(l10n.upNext), findsOneWidget);
        expect(find.text(l10n.allTracks), findsOneWidget);
      });
    });

    testWidgets('displays search query correctly', (WidgetTester tester) async {
      const query = 'Query';
      await tester.runAppTest(() async {
        QueueControl.instance.setSearchedQueue(query, [songWith()]);
        await tester.openPlayerQueueScreen();
        expect(find.text(l10n.upNext), findsOneWidget);
        expect(find.text(l10n.foundByQuery('"$query"'), findRichText: true), findsOneWidget);
      });
    });

    testWidgets('Allows to open the search query from the title', (WidgetTester tester) async {
      const query = 'Query';
      await tester.runAppTest(() async {
        QueueControl.instance.setSearchedQueue(query, [songWith()]);
        await tester.openPlayerQueueScreen();
        await tester.tap(find.byIcon(Icons.chevron_right_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(SearchRoute), findsOneWidget);
        final queryTextField = tester.widget<TextField>(
          find.descendant(
            of: find.byType(SearchRoute),
            matching: find.byType(TextField),
          ),
        );
        expect(queryTextField.controller!.text, query);
        expect(queryTextField.focusNode!.hasFocus, false);
      });
    });
  });

  testWidgets('shows correct track info', (WidgetTester tester) async {
    await tester.runAppTest(() async {
      // Expand the route
      await tester.expandPlayerRoute();

      /// Expect 5 because:
      /// 1 - from [SongTile]
      /// 2 - from [TrackPanel]
      /// 3 and 4 - from [PlayerRoute] - it shows current and previous song arts and animates between them
      /// 5 - also from [PlayerRoute] invisible overlay, used to extract art color

      final currentSong = PlaybackControl.instance.currentSong;
      expect(find.text(currentSong.title), findsNWidgets(3));

      /// Use `textContaining`, because [SongTile] adds duration at the end of the artist
      expect(find.textContaining(currentSong.artist), findsNWidgets(3));
      expect(
        find.byWidgetPredicate((widget) => widget is ContentArt && widget.source == ContentArtSource.song(currentSong)),
        findsNWidgets(5),
      );
    });
  });

  testWidgets('shuffle button works', (WidgetTester tester) async {
    await tester.runAppTest(() async {
      // Expand the route
      await tester.expandPlayerRoute();

      expect(QueueControl.instance.state.shuffled, false);
      await tester.tap(find.byType(ShuffleButton));
      expect(QueueControl.instance.state.shuffled, true);
      await tester.tap(find.byType(ShuffleButton));
      expect(QueueControl.instance.state.shuffled, false);
    });
  });

  testWidgets('loop button works', (WidgetTester tester) async {
    await tester.runAppTest(() async {
      // Expand the route
      await tester.expandPlayerRoute();

      expect(PlayerManager.instance.looping, false);
      await tester.tap(find.byType(LoopButton));
      expect(PlayerManager.instance.looping, true);
      await tester.tap(find.byType(LoopButton));
      expect(PlayerManager.instance.looping, false);
    });
  });

  testWidgets('play previous button works', (WidgetTester tester) async {
    final List<Song> songs = List.unmodifiable([
      songWith(id: 0),
      songWith(id: 1),
      songWith(id: 2),
    ]);
    registerAppSetup(() {
      FakeSweyerPluginPlatform.instance.songs = songs.toList();
    });
    await tester.runAppTest(() async {
      PlaybackControl.instance.changeSong(songs[1]);
      await tester.runAsync(tester.idle);
      final appWidgetChannelObserver = AppWidgetChannelObserver(tester.binding.defaultBinaryMessenger);
      // Expand the route
      await tester.expandPlayerRoute();

      expect(PlaybackControl.instance.currentSong, songs[1]);
      expect(appWidgetChannelObserver.saveWidgetDataLog, []);
      expect(appWidgetChannelObserver.updateWidgetRequests, []);

      await tester.runAsync(() => tester.tap(find.byIcon(Icons.skip_previous_rounded)));
      expect(PlaybackControl.instance.currentSong, songs.first);
      expect(appWidgetChannelObserver.saveWidgetDataLog, [("song", songs.first.contentUri), ("playing", false)]);
      expect(appWidgetChannelObserver.updateWidgetRequests, [AppWidgetControl.appWidgetName]);

      await tester.runAsync(() => tester.tap(find.byIcon(Icons.skip_previous_rounded)));
      expect(PlaybackControl.instance.currentSong, songs.last);
      expect(appWidgetChannelObserver.saveWidgetDataLog, [
        ("song", songs.first.contentUri),
        ("playing", false),
        ("song", songs.last.contentUri),
        ("playing", false),
      ]);
      expect(appWidgetChannelObserver.updateWidgetRequests, [
        AppWidgetControl.appWidgetName,
        AppWidgetControl.appWidgetName,
      ]);
    });
  });

  testWidgets('play next button works', (WidgetTester tester) async {
    final List<Song> songs = List.unmodifiable([
      songWith(id: 0),
      songWith(id: 1),
      songWith(id: 2),
    ]);
    registerAppSetup(() {
      FakeSweyerPluginPlatform.instance.songs = songs.toList();
    });
    await tester.runAppTest(() async {
      PlaybackControl.instance.changeSong(songs[1]);
      await tester.runAsync(tester.idle);
      final appWidgetChannelObserver = AppWidgetChannelObserver(tester.binding.defaultBinaryMessenger);
      // Expand the route
      await tester.expandPlayerRoute();

      expect(PlaybackControl.instance.currentSong, songs[1]);
      expect(appWidgetChannelObserver.saveWidgetDataLog, []);
      expect(appWidgetChannelObserver.updateWidgetRequests, []);

      await tester.runAsync(() => tester.tap(find.byIcon(Icons.skip_next_rounded)));
      expect(PlaybackControl.instance.currentSong, songs.last);
      expect(appWidgetChannelObserver.saveWidgetDataLog, [("song", songs.last.contentUri), ("playing", false)]);
      expect(appWidgetChannelObserver.updateWidgetRequests, [AppWidgetControl.appWidgetName]);

      await tester.runAsync(() => tester.tap(find.byIcon(Icons.skip_next_rounded)));
      expect(PlaybackControl.instance.currentSong, songs.first);
      expect(appWidgetChannelObserver.saveWidgetDataLog, [
        ("song", songs.last.contentUri),
        ("playing", false),
        ("song", songs.first.contentUri),
        ("playing", false),
      ]);
      expect(appWidgetChannelObserver.updateWidgetRequests, [
        AppWidgetControl.appWidgetName,
        AppWidgetControl.appWidgetName,
      ]);
    });
  });

  testWidgets('play/pause button works', (WidgetTester tester) async {
    await tester.runAppTest(() async {
      await tester.runAsync(tester.idle); // Wait for widget events from start to process.
      final appWidgetChannelObserver = AppWidgetChannelObserver(tester.binding.defaultBinaryMessenger);
      // Expand the route
      await tester.expandPlayerRoute();

      tester.binding.asyncBarrier();
      await tester.runAsync(tester.pumpAndSettle);
      await tester.runAsync(tester.idle);
      final button = find.byType(AnimatedPlayPauseButton).hitTestable();

      expect(PlayerManager.instance.playing, false);
      expect(PlayerManager.handler!.running, false);
      expect(appWidgetChannelObserver.saveWidgetDataLog, []);
      expect(appWidgetChannelObserver.updateWidgetRequests, []);

      await tester.runAsync(() => tester.tap(button));
      expect(PlayerManager.instance.playing, true);
      expect(PlayerManager.handler!.running, true);
      expect(appWidgetChannelObserver.saveWidgetDataLog, [("song", songWith().contentUri), ("playing", true)]);
      expect(appWidgetChannelObserver.updateWidgetRequests, [AppWidgetControl.appWidgetName]);

      await tester.runAsync(() => tester.tap(button));
      expect(PlayerManager.instance.playing, false);
      expect(PlayerManager.handler!.running, true, reason: 'Handler should only stop when stopped, not when paused');
      expect(appWidgetChannelObserver.saveWidgetDataLog, [
        ("song", songWith().contentUri),
        ("playing", true),
        ("song", songWith().contentUri),
        ("playing", false),
      ]);
      expect(appWidgetChannelObserver.updateWidgetRequests, [
        AppWidgetControl.appWidgetName,
        AppWidgetControl.appWidgetName,
      ]);

      await tester.pumpAndSettle();
    });
    expect(PlayerManager.handler!.running, false);
  });

  testWidgets('handles back presses correctly', (WidgetTester tester) async {
    await tester.runAppTest(() async {
      await tester.openPlayerQueueScreen();
      await tester.tap(find.byIcon(Icons.queue_rounded));
      await tester.pumpAndSettle();
      expect(find.text(l10n.newPlaylist), findsOneWidget);

      // Simulate resizing the screen due to software keyboard.
      await tester.binding.setSurfaceSize(const Size(kScreenWidth, kScreenHeight / 2));
      await tester.pumpAndSettle();

      // First back press closes software keyboard.
      await tester.binding.setSurfaceSize(kScreenSize);
      await tester.pumpAndSettle();

      // Close the "New playlist" dialog
      await BackButtonInterceptor.popRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text(l10n.upNext), findsOneWidget);
      expect(playerRouteController.value, 1.0);

      // Close the player route
      await BackButtonInterceptor.popRoute();
      await tester.pumpAndSettle();
      expect(find.text(l10n.upNext), findsNothing);
      expect(playerRouteController.value, 0);
    });
  });
}
