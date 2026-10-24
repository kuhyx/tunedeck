/// Loading / error / empty / data state machine used by every list screen.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_library/src/error_views.dart';

/// Builds the data view; [update] replaces the data, [reload] refetches.
typedef LoaderBuilder<T> = Widget Function(
  BuildContext context,
  T data,
  void Function(T data) update,
  Future<void> Function() reload,
);

/// Runs [load] once (and again on reload) and renders the right state.
class AsyncLoader<T> extends StatefulWidget {
  /// Creates a loader. [isEmpty] picks the empty state for loaded data.
  const new({
    required this.load,
    required this.builder,
    required this.isEmpty,
    required this.emptyTitle,
    required this.emptyMessage,
    this.emptyIcon = Icons.music_off,
    this.onLogin,
    super.key,
  });

  /// Fetches the data; may throw (usually a `BackendException`).
  final Future<T> Function() load;

  /// Renders loaded, non-empty data.
  final LoaderBuilder<T> builder;

  /// Whether loaded data counts as empty.
  final bool Function(T data) isEmpty;

  /// Empty-state icon.
  final IconData emptyIcon;

  /// Empty-state title.
  final String emptyTitle;

  /// Empty-state body.
  final String emptyMessage;

  /// Opens the login screen from the logged-out state.
  final VoidCallback? onLogin;

  @override
  State<AsyncLoader<T>> createState() => _AsyncLoaderState<T>();
}

class _AsyncLoaderState<T> extends State<AsyncLoader<T>> {
  T? _data;
  Object? _error;
  StackTrace? _stack;
  var _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.load();
      if (!mounted) {
        return;
      }
      setState(() {
        _data = data;
        _loading = false;
      });
    } on Object catch (e, s) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = e;
        _stack = s;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _error;
    if (error != null) {
      return BackendErrorView(
        error: error,
        stack: _stack,
        onRetry: _run,
        onLogin: widget.onLogin,
      );
    }
    final data = _data as T;
    if (widget.isEmpty(data)) {
      return EmptyState(
        icon: widget.emptyIcon,
        title: widget.emptyTitle,
        message: widget.emptyMessage,
      );
    }
    return widget.builder(
      context,
      data,
      (d) => setState(() => _data = d),
      _run,
    );
  }
}
