import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/atoms/section_label.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/organisms/settings/delete_account/settings_delete_account_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/account_deletion.dart';

final deleteAccountVmProvider = ChangeNotifierProvider.autoDispose(
  (ref) => DeleteAccountViewModel(ref.watch(usersRepositoryProvider)),
);

typedef _Choice = ({WorkspaceDecision decision, String label, String? email});

/// Settings → Delete Account (`/v1/auth/me/deletion`, `/v1/auth/me/delete`).
/// Open to every role: it acts on the user, not on a workspace.
class DeleteAccountScreen extends ConsumerWidget {
  const DeleteAccountScreen({super.key});

  Future<void> _onDelete(
    BuildContext context,
    WidgetRef ref,
    DeleteAccountViewModel vm,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await vm.submit()) return;
    // The router takes the cleared session to the login screen; the root
    // messenger carries the note there.
    await ref.read(sessionControllerProvider.notifier).accountDeleted();
    messenger.showSnackBar(
      const SnackBar(content: Text('Your account was deleted.')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.watch(deleteAccountVmProvider);
    final palette = context.palette;
    final body = OewangFonts.sans(color: palette.foreground, height: 1.4);
    final error = vm.loadError?.message ?? vm.deleteError;

    return Scaffold(
      // FormDrawerHost keeps the form above the keyboard itself, so a panel
      // that replaces the keyboard lands at the bottom at once.
      resizeToAvoidBottomInset: false,
      appBar: const PageAppBar(title: 'Delete Account', backLabel: 'Settings'),
      // The host keeps the form clear of the home indicator itself, so an
      // open panel runs to the screen's edge.
      body: SafeArea(
        bottom: false,
        child: FormDrawerHost(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        'Deleting your account removes your profile and '
                        'personal data, and every workspace only you use. '
                        'This cannot be undone.',
                        style: body,
                      ),
                    ),
                    if (vm.loading)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: CircularProgressIndicator.adaptive(),
                        ),
                      )
                    else if (vm.workspaces.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'Others still use these workspaces. Delete each '
                          'one, or hand it over to a member.',
                          style: body,
                        ),
                      ),
                      for (final w in vm.workspaces) ...[
                        SectionLabel(w.name),
                        _DecisionPicker(workspace: w, vm: vm),
                      ],
                    ],
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Input(
                        label: 'Type ${DeleteAccountViewModel.confirmWord}',
                        hintText: DeleteAccountViewModel.confirmWord,
                        onChanged: vm.setConfirmText,
                      ),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Text(
                          error,
                          textAlign: TextAlign.center,
                          style: OewangFonts.sans(color: OewangColors.coral),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Button(
                  label: 'Delete my account',
                  variant: ButtonVariant.danger,
                  loading: vm.delete.running,
                  onPressed: vm.canDelete
                      ? () => _onDelete(context, ref, vm)
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Delete the workspace, or hand it to one of its members.
class _DecisionPicker extends StatelessWidget {
  const _DecisionPicker({required this.workspace, required this.vm});

  final SharedWorkspace workspace;
  final DeleteAccountViewModel vm;

  @override
  Widget build(BuildContext context) {
    final choices = <_Choice>[
      (
        decision: WorkspaceDecision.delete(workspace.id),
        label: 'Delete workspace',
        email: null,
      ),
      for (final m in workspace.members)
        (
          decision: WorkspaceDecision.transfer(workspace.id, m.userId),
          label: 'Hand over to ${m.name.isEmpty ? m.email : m.name}',
          email: m.email,
        ),
    ];
    final picked = vm.decisions[workspace.id];
    String idOf(_Choice c) => c.decision.toUserId ?? '';
    return Input(
      context: InputContext.select,
      label: 'Then',
      drawerId: workspace.id,
      placeholder: 'Choose',
      entity: EntitySelect<_Choice>(
        value: picked == null
            ? null
            : choices
                  .where((c) => c.decision.toUserId == picked.toUserId)
                  .firstOrNull,
        items: choices,
        labelOf: (c) => c.label,
        subtitleOf: (c) => c.email,
        idOf: idOf,
        sheetTitle: workspace.name,
        onSelected: (c) => vm.decide(c.decision),
      ),
    );
  }
}
