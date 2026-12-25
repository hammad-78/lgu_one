import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lgu_one/utils/flushbar.dart';

/// Reads [query] from the server, skipping the offline cache.
Future<void> fetchFresh(Query query) =>
    query.get(const GetOptions(source: Source.server));

/// Swipe-down-to-reload around a scrolling [child].
///
/// [fetch] asks the server for the data. When it succeeds, [onRefreshed] lets
/// the screen restart its live streams, which also recovers one that had
/// failed. When it fails, what is on screen stays and a message is shown.
///
/// The child must be able to scroll even when its content is short: use
/// [AlwaysScrollableScrollPhysics], or [RefreshableCenter] for messages.
class PullToRefresh extends StatelessWidget {
  static const Duration _timeout = Duration(seconds: 10);

  final Future<void> Function() fetch;
  final VoidCallback onRefreshed;

  /// Also reload when a scroll area inside the page is pulled from its top,
  /// e.g. the text of a full-screen card.
  final bool includeNested;
  final Widget child;

  const PullToRefresh({
    super.key,
    required this.fetch,
    required this.onRefreshed,
    this.includeNested = false,
    required this.child,
  });

  Future<void> _refresh(BuildContext context) async {
    try {
      await fetch().timeout(_timeout);
    } catch (_) {
      if (context.mounted) {
        // Not awaited, so the spinner closes while the message shows.
        unawaited(
          showFlushbar(
            context,
            'Could not refresh. Check your connection and try again.',
            color: Colors.red.shade900,
          ),
        );
      }
      return;
    }
    if (context.mounted) onRefreshed();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () => _refresh(context),
    notificationPredicate: includeNested
        ? (_) => true
        : defaultScrollNotificationPredicate,
    child: child,
  );
}

/// Centers a message (empty or error state) that can still be pulled down.
class RefreshableCenter extends StatelessWidget {
  final Widget child;
  const RefreshableCenter({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: constraints.maxWidth,
            minHeight: constraints.maxHeight,
          ),
          child: Center(child: child),
        ),
      ),
    );
  }
}
