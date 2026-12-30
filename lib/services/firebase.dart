import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:sweyer/firebase_options.dart';
import 'package:sweyer/logic/player/backend.dart';
import 'package:sweyer/utils/error_reporter.dart';

Future<void> initializeFirebaseServices() async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final crashlytics = FirebaseCrashlytics.instance;
  if (kDebugMode) {
    FirebaseFunctions.instance.useFunctionsEmulator('http://localhost/', 5001);
    await crashlytics.setCrashlyticsCollectionEnabled(false);
  }
  ErrorReporter.instance = _CrashlyticsErrorReporter(crashlytics);
  Backend.instance = Backend(fetchArtistInfo: _fetchArtistInfo);
}

class _CrashlyticsErrorReporter implements ErrorReporter {
  _CrashlyticsErrorReporter(this._crashlytics);

  final FirebaseCrashlytics _crashlytics;

  // A failed upload must not reach the uncaught error handler and start another upload.
  Future<void> _send(Future<void> Function() report) async {
    try {
      await report();
    } catch (error, stack) {
      await const LocalErrorReporter().recordError(error, stack, reason: 'reporting to Crashlytics');
    }
  }

  @override
  Future<void> recordError(Object error, StackTrace? stack, {String? reason, bool fatal = false}) =>
      _send(() => _crashlytics.recordError(error, stack, reason: reason, fatal: fatal, printDetails: true));

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) => _send(() => _crashlytics.recordFlutterError(details));
}

Future<Map?> _fetchArtistInfo(String name) async {
  final function = FirebaseFunctions.instance.httpsCallable('getArtistInfoV2');
  try {
    final result = await function.call({'name': name});
    return result.data;
  } on FirebaseFunctionsException catch (ex) {
    if (ex.code == 'unknown') {
      return null;
    }
    rethrow;
  }
}
