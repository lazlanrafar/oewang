import 'package:flutter/material.dart';

/// Pull a data screen down to refetch it. [onRefresh] refreshes the
/// providers the screen watches and completes when they answer, so the
/// spinner (the platform's own on iOS) stays until the data is back.
///
/// Every scroll view under [child] is made always scrollable, so a short
/// list or an `EmptyState` (itself a scroll view) can still be pulled.
class PullToRefresh extends StatelessWidget {
  const PullToRefresh({
    required this.onRefresh,
    required this.child,
    super.key,
  });

  final Future<void> Function() onRefresh;
  final Widget child;

  Future<void> _refresh() async {
    try {
      await onRefresh();
    } on Exception {
      // The screen's provider already shows the failure; rethrown here it
      // would only reach the zone as an uncaught error.
    }
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return RefreshIndicator.adaptive(
      onRefresh: _refresh,
      child: ScrollConfiguration(
        behavior: behavior.copyWith(
          physics: AlwaysScrollableScrollPhysics(
            parent: behavior.getScrollPhysics(context),
          ),
        ),
        child: child,
      ),
    );
  }
}
