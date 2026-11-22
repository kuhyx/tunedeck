import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/paging_footer.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

/// Counts every `reportError`: no burst dedupe hides a report per rebuild.
class _Recorder extends NoopDiagnostics {
  final List<(Object, StackTrace?, String)> reports = [];

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) =>
      reports.add((error, stack, where));
}

/// What `(a, b).wait` throws when [error] fails one side.
Future<Object> _waitError(Object error) async {
  try {
    await (Future.value(1), Future<int>.error(error)).wait;
  } on Object catch (e) {
    return e;
  }
  throw StateError('wait did not fail');
}

/// Hosts [child] under a rebuild trigger so a test can rebuild in place.
class _Host extends StatefulWidget {
  const new({required this.child});
  final Widget Function() child;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => widget.child();
}

void main() {
  late _Recorder d;

  setUp(() {
    d = _Recorder();
    Diagnostics.instance = d;
    addTearDown(() => Diagnostics.instance = const NoopDiagnostics());
  });

  group('BackendErrorView', () {
    testWidgets('shows "Copy for Claude" and reports once per error', (
      tester,
    ) async {
      var error = StateError('boom');
      final stack = StackTrace.current;
      await pumpApp(
        tester,
        _Host(
          child: () =>
              BackendErrorView(error: error, stack: stack, onRetry: () {}),
        ),
      );
      expect(find.text('Copy for Claude'), findsOneWidget);
      expect(d.reports.single, (error, stack, 'BackendErrorView'));

      final host = tester.state<_HostState>(find.byType(_Host));
      host.rebuild();
      await tester.pump();
      expect(d.reports, hasLength(1));

      error = StateError('boom again');
      host.rebuild();
      await tester.pump();
      expect(d.reports, hasLength(2));
      expect(d.reports.last.$1, same(error));
    });

    testWidgets('without a stack: reports the current one', (tester) async {
      await pumpApp(
        tester,
        BackendErrorView(error: networkDown, onRetry: () {}),
      );
      expect(d.reports.single.$2, isNotNull);
    });

    for (final (name, make) in <(String, Future<Object> Function())>[
      ('not_logged_in', () async => notLoggedIn),
      ('youtube_unavailable', () async => ytUnavailable),
      ('wrapped not_logged_in', () => _waitError(notLoggedIn)),
    ]) {
      testWidgets('$name: an expected state, not a break', (tester) async {
        final error = await make();
        await pumpApp(tester, BackendErrorView(error: error, onRetry: () {}));
        expect(d.reports, isEmpty);
        expect(find.text('Copy for Claude'), findsNothing);
      });
    }
  });

  testWidgets('paging footer: copy icon beside Retry, one report', (
    tester,
  ) async {
    await pumpApp(
      tester,
      _Host(
        child: () => ListView(
          children: [
            pagingFooter(
              error: networkDown,
              hasNext: true,
              busy: false,
              plain: true,
              onLoad: () {},
              where: 'search',
            )!,
          ],
        ),
      ),
    );
    expect(find.byTooltip('Copy'), findsOneWidget);
    expect(find.bySemanticsLabel('Copy for Claude'), findsOneWidget);
    expect(find.bySemanticsLabel('Retry'), findsOneWidget);
    tester.state<_HostState>(find.byType(_Host)).rebuild();
    await tester.pump();
    expect(d.reports.single.$3, 'search');
  });
}
