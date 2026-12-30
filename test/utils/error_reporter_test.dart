import '../observer/error_reporter.dart';
import '../test.dart';

void main() {
  group('Local error reporting', () {
    final messages = <String>[];

    setUp(() {
      messages.clear();
      final originalPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => messages.add(message!);
      addTearDown(() => debugPrint = originalPrint);
    });

    test('reports startup failures before preferences and services are initialized', () async {
      expect(Prefs.isInitialized, isFalse);
      expect(ErrorReporter.instance, isA<LocalErrorReporter>());
      await reportError(StateError('startup failed'), StackTrace.fromString('startup stack'));

      expect(messages.single, contains('Fatal error'));
      expect(messages.single, contains('startup failed'));
      expect(messages.single, contains('startup stack'));
    });

    test('includes the reason for a handled error without a stack trace', () async {
      await ErrorReporter.instance.recordError('invalid metadata', null, reason: 'parsing a song');

      expect(messages.single, contains('parsing a song'));
      expect(messages.single, contains('invalid metadata'));
      expect(messages.single, isNot(contains('Fatal')));
    });

    test('presents the original framework details locally before startup completes', () async {
      final originalPresentError = FlutterError.presentError;
      addTearDown(() => FlutterError.presentError = originalPresentError);
      final presented = <FlutterErrorDetails>[];
      FlutterError.presentError = presented.add;
      final details = FlutterErrorDetails(exception: StateError('layout failed'));

      await reportFlutterError(details);
      expect(presented, [same(details)]);
    });

    test('handles isolate messages with a serialized or missing stack trace', () async {
      await reportIsolateError(['first failure', 'isolate stack']);
      await reportIsolateError(['second failure', null]);

      expect(messages, hasLength(2));
      expect(messages.first, contains('isolate stack'));
      expect(messages.last, contains('second failure'));
    });
  });

  test('uncaught and framework errors go to the installed reporter with the right severity', () async {
    final reporter = TestErrorReporter(throwFatalErrors: false);
    await reportError(StateError('uncaught'), StackTrace.current);
    await reportIsolateError(['isolate error', null]);
    await reportFlutterError(FlutterErrorDetails(exception: StateError('framework')));

    expect(reporter.fatalErrorCount, 2);
    expect(reporter.nonFatalErrorCount, 1);
  });

  test('the test reporter fails on unexpected fatal errors', () async {
    TestErrorReporter();
    final error = StateError('unexpected');
    await expectLater(reportError(error, StackTrace.current), throwsA(same(error)));
  });
}
