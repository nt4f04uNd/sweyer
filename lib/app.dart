import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sweyer/media_query_wrapper.dart';
import 'package:sweyer/sweyer.dart';
import 'package:sweyer/constants.dart' as constants;

void _logReportingFailure(Object error, StackTrace stack) {
  // Even a failure in the local logger must not re-enter the global handlers.
  const LocalErrorReporter().recordError(error, stack, reason: 'reporting an error').ignore();
}

void _showDeveloperError(Object error, StackTrace? stack) {
  try {
    if (Prefs.isInitialized && Prefs.devMode.get()) {
      ShowFunctions.instance.showError(errorDetails: buildErrorReport(error, stack));
    }
  } catch (failure, trace) {
    // A broken preference or snackbar must not hide the original error.
    _logReportingFailure(failure, trace);
  }
}

Future<void> reportError(Object error, StackTrace? stack) async {
  _showDeveloperError(error, stack);
  await ErrorReporter.instance.recordError(error, stack, fatal: true);
}

Future<void> reportFlutterError(FlutterErrorDetails details) async {
  _showDeveloperError(details.exception, details.stack);
  await ErrorReporter.instance.recordFlutterError(details);
}

/// Isolate error messages contain strings, including the optional stack trace.
Future<void> reportIsolateError(dynamic message) {
  final [String error, String? stack] = message as List;
  return reportError(error, stack == null ? null : StackTrace.fromString(stack));
}

@visibleForTesting
RawReceivePort installErrorHandlers() {
  void handle(Future<void> Function() report) {
    unawaited(Future<void>.sync(report).catchError(_logReportingFailure));
  }

  FlutterError.onError = (details) => handle(() => reportFlutterError(details));
  PlatformDispatcher.instance.onError = (error, stack) {
    handle(() => reportError(error, stack));
    return true;
  };
  final port = RawReceivePort((dynamic message) => handle(() => reportIsolateError(message)));
  Isolate.current.addErrorListener(port.sendPort);
  return port;
}

class _WidgetsBindingObserver extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      /// This ensures that proper UI will be applied when activity is resumed.
      ///
      /// See:
      /// * https://github.com/flutter/flutter/issues/21265
      /// * https://github.com/ryanheise/audio_service/issues/662
      ///
      /// [SystemUiOverlayStyle.statusBarBrightness] is only honored on iOS,
      /// so I can safely use that here.
      final lastUi = SystemUiStyleController.instance.lastUi;
      SystemUiStyleController.instance.setSystemUiOverlay(
        SystemUiStyleController.instance.lastUi.copyWith(
          statusBarBrightness: lastUi.statusBarBrightness == null || lastUi.statusBarBrightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
        ),
      );

      /// Defensive programming if I some time later decide to add iOS support.
      SystemUiStyleController.instance.setSystemUiOverlay(
        SystemUiStyleController.instance.lastUi.copyWith(
          statusBarBrightness: lastUi.statusBarBrightness == Brightness.dark ? Brightness.light : Brightness.dark,
        ),
      );
    }
  }
}

Future<void> runSweyer({Future<void> Function()? initializeServices}) async {
  final WidgetsBinding binding = WidgetsFlutterBinding.ensureInitialized();
  // Handle startup failures locally, even before preferences or remote services are ready.
  installErrorHandlers();

  // Disabling automatic system UI adjustment, which causes system nav bar
  // color to be reverted to black when the bottom player route is being expanded.
  //
  // Related to https://github.com/flutter/flutter/issues/40590
  for (RenderView renderView in binding.renderViews) {
    renderView.automaticSystemUiAdjustment = false;
  }
  await NFPrefs.initialize();
  await initializeServices?.call();
  WidgetsBinding.instance.addObserver(_WidgetsBindingObserver());

  await DeviceInfoControl.instance.init();
  ThemeControl.instance.init();
  ThemeControl.instance.initSystemUi();
  await Permissions.instance.init();
  await ContentControl.instance.init();

  runApp(const ProviderScope(child: App()));
}

class App extends StatefulWidget {
  const App({
    super.key,
    this.debugShowCheckedModeBanner = true,
  });

  final bool debugShowCheckedModeBanner;

  static NFThemeData nfThemeData = NFThemeData(
    systemUiStyle: staticTheme.systemUiThemeExtension.black,
    modalSystemUiStyle: staticTheme.systemUiThemeExtension.modal,
    bottomSheetSystemUiStyle: staticTheme.systemUiThemeExtension.bottomSheet,
  );

  static void rebuildAllChildren() {
    void rebuild(Element el) {
      el.markNeedsBuild();
      el.visitChildren(rebuild);
    }

    (AppRouter.instance.navigatorKey.currentContext as Element?)!.visitChildren(rebuild);
  }

  @override
  _AppState createState() => _AppState();
}

late SlidableController _playerRouteController;
late SlidableController _drawerController;

/// TODO: https://github.com/nt4f04uNd/sweyer/issues/81#issuecomment-1335575679
/// This is a hack.
///
/// [playerRouteController] is used inside [PlayerInterfaceColorStyleControl], which
/// is faked and initialized before the app actually runs, meaning that
/// at some point it could use uninitialized [playerRouteController].
///
/// This happens in [testAppGoldens] with playerInterfaceColorStylesToTest: {PlayerInterfaceColorStyle.themeBackgroundColor},
/// `player_route.player_route` can be used as an example of this.
bool playerRouteControllerInitialized = false;
SlidableController get playerRouteController => _playerRouteController;
SlidableController get drawerController => _drawerController;

class _AppState extends State<App> with TickerProviderStateMixin {
  @override
  void initState() {
    super.initState();
    _drawerController = SlidableController(
      vsync: this,
      springDescription: DismissibleRoute.springDescription,
    );
    _playerRouteController = SlidableController(
      vsync: this,
      springDescription: playerRouteSpringDescription,
    );
    playerRouteControllerInitialized = true;
    NFWidgets.init(
      navigatorKey: AppRouter.instance.navigatorKey,
      routeObservers: [routeObserver, homeRouteObserver],
    );
  }

  @override
  void dispose() {
    _playerRouteController.dispose();
    _drawerController.dispose();
    playerRouteControllerInitialized = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MediaQueryWrapper(
      child: Consumer(
        builder: (context, ref, child) {
          final materialAppSwitchesState = ref.watch(materialAppSwitchesStateHolderProvider.select((value) => value));
          return StreamBuilder(
            stream: ThemeControl.instance.themeChanging,
            builder: (BuildContext context, AsyncSnapshot snapshot) {
              final theme = ThemeControl.instance.theme;
              return NFTheme(
                data: App.nfThemeData,
                child: MaterialApp.router(
                  showPerformanceOverlay: materialAppSwitchesState.showPerformanceOverlay,
                  checkerboardRasterCacheImages: materialAppSwitchesState.checkerboardRasterCacheImages,
                  showSemanticsDebugger: materialAppSwitchesState.showSemanticsDebugger,
                  debugShowCheckedModeBanner: widget.debugShowCheckedModeBanner,
                  title: constants.Config.applicationTitle,
                  theme: theme,
                  color: theme.colorScheme.primary,
                  supportedLocales: constants.Config.supportedLocales,
                  scrollBehavior: _ScrollBehavior(),
                  localizationsDelegates: AppLocalizations.localizationsDelegates,
                  routerDelegate: AppRouter.instance,
                  routeInformationParser: AppRouteInformationParser(),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ScrollBehavior extends ScrollBehavior {
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) {
    final theme = Theme.of(context);
    return GlowingOverscrollIndicator(
      axisDirection: details.direction,
      color: theme.colorScheme.secondaryContainer,
      child: child,
    );
  }
}
