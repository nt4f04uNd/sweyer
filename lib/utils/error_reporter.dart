import 'package:flutter/foundation.dart';

/// Errors stay on the device until a build explicitly installs another reporter.
abstract interface class ErrorReporter {
  static ErrorReporter instance = const LocalErrorReporter();

  Future<void> recordError(Object error, StackTrace? stack, {String? reason, bool fatal = false});

  Future<void> recordFlutterError(FlutterErrorDetails details);
}

class LocalErrorReporter implements ErrorReporter {
  const LocalErrorReporter();

  @override
  Future<void> recordError(Object error, StackTrace? stack, {String? reason, bool fatal = false}) async {
    final label = fatal ? 'Fatal error' : 'Error';
    debugPrint('$label${reason == null ? '' : ' ($reason)'}: ${buildErrorReport(error, stack)}');
  }

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) async {
    // Calling reportError here would re-enter FlutterError.onError.
    FlutterError.presentError(details);
  }
}

String buildErrorReport(Object error, StackTrace? stack) => stack == null ? '$error' : '$error\n\n$stack';
