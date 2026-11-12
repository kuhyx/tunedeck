import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

void main() {
  late ScriptedBackend b;
  Feed? result;
  var closed = false;

  setUp(() {
    b = ScriptedBackend();
    result = null;
    closed = false;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showAddFeedSheet(context, b);
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  test('validateFeedUrl accepts only http(s) with a host', () {
    expect(validateFeedUrl('https://a.example/rss'), isNull);
    expect(validateFeedUrl(' http://a.example/rss '), isNull);
    expect(validateFeedUrl(''), 'Paste a feed URL');
    expect(validateFeedUrl('ftp://a.example/rss'), 'Use an http(s) URL');
    expect(validateFeedUrl('https://'), 'Use an http(s) URL');
    expect(validateFeedUrl('not a url'), 'Use an http(s) URL');
  });

  testWidgets('invalid URL shows an error and stays open', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'ftp://x');
    await tester.tap(find.bySemanticsLabel('Subscribe'));
    await tester.pump();
    expect(find.text('Use an http(s) URL'), findsOneWidget);
    expect(closed, isFalse);
  });

  testWidgets('URL subscribe trims and returns the feed', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), ' https://a.example/rss ');
    await tester.tap(find.bySemanticsLabel('Subscribe'));
    await tester.pumpAndSettle();
    expect(result?.url, 'https://a.example/rss');
  });

  testWidgets('subscribe failure is shown inline', (tester) async {
    b.failing = {'rssSubscribe'};
    await open(tester);
    await tester.enterText(find.byType(TextField), 'https://a.example/rss');
    await tester.tap(find.bySemanticsLabel('Subscribe'));
    await tester.pumpAndSettle();
    expect(find.text('boom'), findsOneWidget);
    expect(closed, isFalse);
  });

  testWidgets('search lists results and subscribes on tap', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'lex');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show lex'));
    await tester.pumpAndSettle();
    expect(result?.url, 'https://example.invalid/lex.rss');
  });

  testWidgets('blank search does nothing; search error shown', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Search podcasts'));
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
    b.failing = {'rssSearch'};
    await tester.enterText(find.byType(TextField), 'lex');
    await tester.tap(find.bySemanticsLabel('Search podcasts'));
    await tester.pumpAndSettle();
    expect(find.text('boom'), findsOneWidget);
  });

  testWidgets('empty search result says so', (tester) async {
    final empty = _NoResults();
    await tester.pumpWidget(wrap(Scaffold(body: AddFeedSheet(backend: empty))));
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.tap(find.bySemanticsLabel('Search podcasts'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.search_off), findsOneWidget);
  });
}

class _NoResults extends FakeBackend {
  @override
  Future<List<Feed>> rssSearch(String query) async => const [];
}
