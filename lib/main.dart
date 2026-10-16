import 'package:flutter/material.dart';
import 'package:tunedeck/host/host_status_page.dart';

// coverage:ignore-line -- the entry point; TunedeckApp itself is tested.
void main() => runApp(const TunedeckApp());

/// Root widget.
class TunedeckApp extends StatelessWidget {
  /// Creates the app; [home] is injectable for tests.
  const new({this.home = const HostStatusPage(), super.key});

  /// First screen shown.
  final Widget home;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'tunedeck',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB8862E),
          brightness: Brightness.dark,
        ),
      ),
      home: home,
    );
  }
}
