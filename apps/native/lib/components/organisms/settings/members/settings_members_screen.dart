import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/molecules/confirm_dialog.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/molecules/pull_to_refresh.dart';
import 'package:oewang/components/molecules/text_field_dialog.dart';
import 'package:oewang/components/organisms/settings/members/settings_members_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/workspace.dart';

final membersVmProvider = ChangeNotifierProvider.autoDispose<MembersViewModel>((
  ref,
) {
  ref.watch(
    sessionControllerProvider.select((s) => s.valueOrNull?.workspaceId),
  );
  return MembersViewModel(ref.watch(workspacesRepositoryProvider));
});

const _roles = ['owner', 'admin', 'member'];

String _roleLabel(String role) => switch (role) {
  'owner' => 'Owner',
  'admin' => 'Admin',
  _ => 'Member',
};

/// Settings → Members: who is in the workspace and their role
/// (`GET /v1/workspaces/current/members`). An owner or admin invites by
/// email, changes a role and removes a member; every other role reads the
/// list. Nothing is decided here beyond hiding the controls: the API
/// refuses what the role may not do and audits what it allows.
class MembersScreen extends ConsumerWidget {
  const MembersScreen({super.key});

  static Future<String?> _pickRole(BuildContext context, {String? current}) =>
      showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final role in _roles)
                ListRow(
                  title: _roleLabel(role),
                  selected: role == current,
                  onTap: () => Navigator.of(ctx).pop(role),
                ),
            ],
          ),
        ),
      );

  static void _say(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _invite(BuildContext context, MembersViewModel vm) async {
    final email = await showTextFieldDialog(
      context,
      title: 'Invite by email',
      confirmLabel: 'Next',
      placeholder: 'name@example.com',
      autofillHints: const [AutofillHints.email],
    );
    if (email == null || email.trim().isEmpty || !context.mounted) return;
    final role = await _pickRole(context);
    if (role == null || !context.mounted) return;
    final error = await vm.invite(email, role);
    if (!context.mounted) return;
    _say(context, error?.message ?? 'Invitation sent to ${email.trim()}.');
  }

  Future<void> _manage(
    BuildContext context,
    MembersViewModel vm,
    WorkspaceMember m,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListRow(
              icon: CupertinoIcons.person_badge_plus,
              title: 'Change role',
              onTap: () => Navigator.of(ctx).pop('role'),
            ),
            ListRow(
              icon: CupertinoIcons.person_badge_minus,
              title: 'Remove from workspace',
              destructive: true,
              onTap: () => Navigator.of(ctx).pop('remove'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    AppError? error;
    if (action == 'role') {
      final role = await _pickRole(context, current: m.role);
      if (role == null || role == m.role || !context.mounted) return;
      error = await vm.setRole(m.userId, role);
    } else {
      final ok = await showConfirmDialog(
        context,
        title: 'Remove member?',
        message: '${m.email} loses access to this workspace.',
        confirmLabel: 'Remove',
      );
      if (!ok || !context.mounted) return;
      error = await vm.remove(m.userId);
    }
    if (error != null && context.mounted) _say(context, error.message);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.watch(membersVmProvider);
    final canManage = ref.watch(canWriteProvider);
    return Scaffold(
      appBar: PageAppBar(
        title: 'Members',
        backLabel: 'Settings',
        actions: [
          if (canManage)
            IconButton(
              tooltip: 'Invite',
              onPressed: vm.busy ? null : () => _invite(context, vm),
              icon: const Icon(CupertinoIcons.person_add),
            ),
        ],
      ),
      body: SafeArea(
        child: PullToRefresh(
          onRefresh: vm.load,
          child: vm.loading
              ? const Center(child: CircularProgressIndicator())
              : vm.error != null && vm.members.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      vm.error!.message,
                      textAlign: TextAlign.center,
                      style: OewangFonts.sans(color: OewangColors.coral),
                    ),
                  ),
                )
              : ListView(
                  children: [
                    for (final m in vm.members)
                      _MemberRow(
                        member: m,
                        onTap: canManage && !vm.busy
                            ? () => _manage(context, vm, m)
                            : null,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, this.onTap});
  final WorkspaceMember member;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final name = member.name?.trim() ?? '';
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? member.email : name,
                    style: OewangFonts.sans(color: palette.foreground),
                  ),
                  if (name.isNotEmpty)
                    Text(
                      member.email,
                      style: OewangFonts.sans(
                        color: palette.mutedForeground,
                        fontSize: OewangFonts.small,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              _roleLabel(member.role),
              style: OewangFonts.sans(color: palette.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}
