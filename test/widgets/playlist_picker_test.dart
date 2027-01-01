import 'package:back_button_interceptor/back_button_interceptor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sweyer/widgets/playlist_picker.dart';
import 'package:sweyer_plugin/sweyer_plugin.dart';

import '../observer/observer.dart';
import '../test.dart';

void main() {
  final picker = find.byType(PlaylistPicker);
  final done = find.widgetWithText(ElevatedButton, l10n.done);
  final search = find.descendant(of: picker, matching: find.byIcon(Icons.search_rounded));
  final field = find.descendant(of: picker, matching: find.byType(TextField));

  Future<void> openPicker(WidgetTester tester) async {
    await tester.longPress(find.byType(SongTile).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SongTile).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.playlist_add_rounded));
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
  }

  List<int> tracks(String name) =>
      ContentControl.instance.state.playlists.singleWhere((playlist) => playlist.name == name).songIds;

  late _PlaylistPlatform platform;
  setUp(() {
    registerAppSetup(() {
      platform = _PlaylistPlatform(TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger);
      SweyerPluginPlatform.instance = platform;
      platform.songs = [
        songWith(id: 0, dateModified: 3),
        songWith(id: 1, dateModified: 2),
        songWith(id: 2, dateModified: 1),
      ];
      platform.playlists = [
        playlistWith(id: 10, name: 'Morning', songIds: [0]),
        playlistWith(id: 11, name: 'Night Drive', songIds: []),
        playlistWith(id: 12, name: 'Workout', songIds: []),
      ];
    });
  });

  testWidgets('adds tracks once in library order to all selected playlists, including hidden matches', (tester) async {
    await tester.runAppTest(() async {
      await openPicker(tester);
      expect(tester.widget<ElevatedButton>(done).enabled, isFalse);
      await tester.tap(find.text('Morning'));
      await tester.pumpAndSettle();
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(field, 'DRIVE');
      await tester.pumpAndSettle();
      expect(find.text('Morning'), findsNothing);
      expect(find.text('Workout'), findsNothing);
      await tester.tap(find.text('Night Drive'));
      await tester.pumpAndSettle();
      expect(tracks('Morning'), [0]);
      expect(tracks('Night Drive'), isEmpty);

      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(ContentControl.instance.selectionNotifier.value, isNull);
      expect(tracks('Morning'), [0, 1, 2]);
      expect(tracks('Night Drive'), [1, 2]);
      expect(tracks('Workout'), isEmpty);
    });
  });

  testWidgets('clearing search and going back preserve the original track selection without writing', (tester) async {
    await tester.runAppTest(() async {
      await openPicker(tester);
      final source = ContentControl.instance.selectionNotifier.value!;
      await tester.tap(find.text('Morning'));
      await tester.pumpAndSettle();
      await tester.tap(search);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * kScreenPixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(field, 'missing');
      await tester.pumpAndSettle();
      expect(find.text(l10n.searchNothingFound), findsOneWidget);
      expect(tester.getBottomRight(done).dy, lessThanOrEqualTo(kScreenHeight - 300));
      await tester.tap(find.descendant(of: picker, matching: find.byIcon(Icons.clear_rounded)));
      await tester.pumpAndSettle();
      expect(find.text('Morning'), findsOneWidget);

      tester.view.resetViewInsets();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await BackButtonInterceptor.popRoute();
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(picker, findsOneWidget);
      expect(tester.widget<ElevatedButton>(done).enabled, isTrue);
      await BackButtonInterceptor.popRoute();
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(ContentControl.instance.selectionNotifier.value, same(source));
      expect(source.data.map((entry) => entry.data.id), unorderedEquals([1, 2]));
      expect(tracks('Morning'), [0]);
    });
  });

  testWidgets('creating a playlist selects it alongside existing choices', (tester) async {
    await tester.runAppTest(() async {
      await openPicker(tester);
      await tester.tap(find.text('Morning'));
      await tester.pumpAndSettle();
      await tester.tap(search);
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Weekend');
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.newPlaylist));
      await tester.pumpAndSettle();
      expect(tester.widget<AppTextField>(find.byType(AppTextField)).controller!.text, 'Weekend');
      await tester.tap(find.text(l10n.create));
      await tester.pumpAndSettle();
      expect(tracks('Weekend'), isEmpty);

      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(tracks('Weekend'), [1, 2]);
      expect(tracks('Morning'), [0, 1, 2]);
    });
  });

  testWidgets('a failed playlist can be retried without duplicating successful additions', (tester) async {
    final toast = ToastChannelObserver(tester);
    await tester.runAppTest(() async {
      CrashlyticsObserver();
      platform.failOnce = 11;
      await openPicker(tester);
      await tester.tap(find.text('Night Drive'));
      await tester.tap(find.text('Morning'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(done));
      await tester.pumpAndSettle();

      expect(toast.toastMessagesLog, [l10n.oopsErrorOccurred]);
      expect(find.text(l10n.selected('1')), findsOneWidget);
      expect(tracks('Morning'), [0, 1, 2]);
      expect(tracks('Night Drive'), isEmpty);
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(tracks('Morning'), [0, 1, 2]);
      expect(tracks('Night Drive'), [1, 2]);
    });
  });
}

class _PlaylistPlatform extends FakeSweyerPluginPlatform {
  _PlaylistPlatform(super.messenger);

  int? failOnce;

  @override
  Future<void> insertSongsInPlaylist({required int index, required List<int> songIds, required int playlistId}) async {
    if (playlistId == failOnce) {
      failOnce = null;
      throw const SweyerPluginIoException();
    }
    await super.insertSongsInPlaylist(index: index, songIds: songIds, playlistId: playlistId);
  }

  @override
  Future<void> createPlaylist(String name) async {
    final existing = await retrievePlaylists();
    final playlist = playlistWith(id: 13, name: name, songIds: []);
    playlistsFactory = () => [...existing, playlist.toMap()];
  }
}
