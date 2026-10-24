import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

class _Recorder extends NoopDiagnostics {
  final List<(Object, StackTrace?, String)> reports = [];

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) =>
      reports.add((error, stack, where));
}

void main() {
  late _Recorder d;

  setUp(() {
    d = _Recorder();
    Diagnostics.instance = d;
    addTearDown(() => Diagnostics.instance = const NoopDiagnostics());
  });

  test('a break is reported with its stack and where', () {
    final error = StateError('boom');
    final stack = StackTrace.current;
    reportBreak(error, stack, where: 'home');
    expect(d.reports.single, (error, stack, 'home'));
  });

  test('a missing stack becomes the current one', () {
    reportBreak(StateError('boom'), null, where: 'home');
    expect(d.reports.single.$2, isNotNull);
  });

  test('logged out and no-YouTube are expected states', () {
    for (final code in [ErrorCode.notLoggedIn, ErrorCode.youtubeUnavailable]) {
      final e = BackendException(code, 'x');
      expect(isExpectedState(e), isTrue);
      reportBreak(e, null, where: 'home');
    }
    expect(
      isExpectedState(const BackendException(ErrorCode.network, 'x')),
      isFalse,
    );
    expect(isExpectedState(StateError('x')), isFalse);
    expect(d.reports, isEmpty);
  });
}
