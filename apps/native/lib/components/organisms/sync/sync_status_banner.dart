import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/organisms/sync/sync_issues_sheet.dart';
import 'package:oewang/config/dependencies.dart';

String _changes(int n) => '$n change${n == 1 ? '' : 's'}';

/// One status line for the offline queue, shared by every tab (MOB-6): offline,
/// syncing, and the writes that need the person. Tapping it when something
/// was refused or is in conflict opens [SyncIssuesSheet] (MOB-7).
class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncStatusProvider);
    if (s.isIdle) return const SizedBox.shrink();
    final issues = s.failed + s.conflicts;
    final title = switch ((s.online, s.pending)) {
      (false, 0) => 'Offline',
      (false, final n) => 'Offline, ${_changes(n)} saved on this device',
      (true, 0) => 'Some changes need you',
      (true, final n) => 'Syncing ${_changes(n)}',
    };
    final subtitle = [
      if (s.conflicts > 0) '${s.conflicts} changed elsewhere',
      if (s.failed > 0) '${s.failed} refused',
    ].join(', ');

    return Semantics(
      liveRegion: true,
      child: ListRow(
        dense: true,
        icon: issues > 0
            ? CupertinoIcons.exclamationmark_triangle
            : s.online
            ? CupertinoIcons.cloud_upload
            : CupertinoIcons.wifi_slash,
        title: title,
        subtitle: issues == 0 ? null : '$subtitle. Tap to review',
        onTap: issues == 0 ? null : () => SyncIssuesSheet.show(context),
      ),
    );
  }
}
