import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/host/core_channel.dart';
import 'package:tunedeck/host/host_status_page.dart';
import 'package:tunedeck/main.dart';

void main() {
  const channel = MethodChannel(CoreChannel.name);
  late List<String> calls;
  late Map<String, String> replies;

  setUp(() {
    calls = [];
    replies = {
      'ytdlp_version': '{"version": null}',
      'ytdlp_update': '{"version": "2026.10.10.211620", "updated": true}',
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final method =
              (call.arguments as Map<Object?, Object?>)['method']! as String;
          calls.add(method);
          return replies[method];
        });
  });

  testWidgets('shows not-downloaded, then the version after an update', (
    tester,
  ) async {
    await tester.pumpWidget(const TunedeckApp());
    await tester.pump();
    expect(find.text('yt-dlp not downloaded yet'), findsOneWidget);

    await tester.tap(find.text('Update yt-dlp'));
    await tester.pump();
    expect(find.text('yt-dlp 2026.10.10.211620'), findsOneWidget);
    expect(calls, ['ytdlp_version', 'ytdlp_update']);
  });

  testWidgets('shows the error code from the host', (tester) async {
    replies['ytdlp_version'] =
        '{"error": {"code": "network", "message": "offline"}}';
    await tester.pumpWidget(const MaterialApp(home: HostStatusPage()));
    await tester.pump();
    expect(find.text('error: network offline'), findsOneWidget);
  });

  testWidgets('a reply after the page is gone is dropped', (tester) async {
    final gate = Completer<String>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) => gate.future);
    await tester.pumpWidget(const MaterialApp(home: HostStatusPage()));
    await tester.pumpWidget(const SizedBox());
    gate.complete('{"version": "x"}');
    await tester.pump();
    expect(find.byType(HostStatusPage), findsNothing);
  });
}
