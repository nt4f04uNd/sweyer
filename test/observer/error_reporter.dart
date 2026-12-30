import '../test.dart';

/// Counts reported errors and fails the test on unexpected fatal errors.
class TestErrorReporter implements ErrorReporter {
  TestErrorReporter({this.throwFatalErrors = true}) {
    final previous = ErrorReporter.instance;
    ErrorReporter.instance = this;
    addTearDown(() {
      ErrorReporter.instance = previous;
    });
  }

  static TestErrorReporter get instance => ErrorReporter.instance as TestErrorReporter;

  final bool throwFatalErrors;

  int get nonFatalErrorCount => _nonFatalErrorCount;
  int _nonFatalErrorCount = 0;

  int get fatalErrorCount => _fatalErrorCount;
  int _fatalErrorCount = 0;

  int get errorCount => _fatalErrorCount + _nonFatalErrorCount;

  @override
  Future<void> recordError(Object error, StackTrace? stack, {String? reason, bool fatal = false}) async {
    if (fatal) {
      _fatalErrorCount++;
      if (throwFatalErrors) {
        Error.throwWithStackTrace(error, stack ?? StackTrace.current);
      }
    } else {
      _nonFatalErrorCount++;
    }
  }

  @override
  Future<void> recordFlutterError(FlutterErrorDetails details) => recordError(details.exception, details.stack);
}
