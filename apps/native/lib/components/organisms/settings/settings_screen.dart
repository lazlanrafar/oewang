import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oewang/components/atoms/section_label.dart';
import 'package:oewang/components/molecules/confirm_dialog.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/organisms/auth/auth_passkey_view_model.dart';
import 'package:oewang/components/organisms/settings/profile/settings_user_profile_header.dart';
import 'package:oewang/components/organisms/settings/workspace/settings_workspace_card.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/constants/legal_links.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/data/dto/currency_catalog.dart';
import 'package:url_launcher/url_launcher.dart';

/// IMG_1844 + IMG_2244 — More tab. Grouped list of settings entries.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const _Header(),
            Divider(height: 1, color: palette.border),
            Expanded(
              // Gray backdrop shows through the gaps between sections; rows and
              // labels paint a white (background) card on top — mirrors the
              // transactions Daily view grouping.
              child: ColoredBox(
                color: palette.border.withValues(alpha: 0.5),
                child: ListView(
                  children: [
                    const UserProfileHeader(),
                    const WorkspaceCard(),
                    const SectionLabel('Assistant'),
                    ListRow(
                      icon: CupertinoIcons.chat_bubble,
                      title: 'Chat',
                      onTap: () => context.push(AppRoutes.chat),
                    ),
                    ListRow(
                      icon: CupertinoIcons.archivebox,
                      title: 'Vault',
                      subtitle: 'Receipts, statements and attachments',
                      onTap: () => context.push(AppRoutes.vault),
                    ),
                    const SectionLabel('Trans.'),
                    ListRow(
                      icon: CupertinoIcons.repeat,
                      title: 'Repeat Setting',
                      trailing: const _ComingSoonBadge(),
                      trailingLabel: 'Coming soon',
                      onTap: () => _comingSoon(context, 'Repeat Setting'),
                    ),
                    ListRow(
                      icon: CupertinoIcons.doc_on_doc,
                      title: 'Copy-Paste Settings',
                      trailing: const _ComingSoonBadge(),
                      trailingLabel: 'Coming soon',
                      onTap: () => _comingSoon(context, 'Copy-Paste Settings'),
                    ),
                    const SectionLabel('Category/Accounts'),
                    ListRow(
                      icon: CupertinoIcons.add_circled,
                      title: 'Income Category Setting',
                      onTap: () => context.push(AppRoutes.categoriesIncome),
                    ),
                    ListRow(
                      icon: CupertinoIcons.minus_circle,
                      title: 'Expenses Category Setting',
                      onTap: () => context.push(AppRoutes.categoriesExpense),
                    ),
                    ListRow(
                      icon: CupertinoIcons.creditcard,
                      title: 'Accounts Setting',
                      subtitle:
                          'Account Group, Accounts, Include in totals, Transfer',
                      onTap: () => context.push(AppRoutes.accountsSettings),
                    ),
                    ListRow(
                      icon: CupertinoIcons.chart_pie,
                      title: 'Budget Setting',
                      onTap: () => context.push(AppRoutes.budgetSettings),
                    ),
                    const SectionLabel('Settings'),
                    ListRow(
                      icon: CupertinoIcons.arrow_clockwise,
                      title: 'Backup',
                      subtitle: 'Export, Import, A complete reset',
                      trailing: const _ComingSoonBadge(),
                      trailingLabel: 'Coming soon',
                      onTap: () => _comingSoon(context, 'Backup'),
                    ),
                    ListRow(
                      icon: CupertinoIcons.lock,
                      title: 'Passcode',
                      trailing: const _ComingSoonBadge(),
                      trailingLabel: 'Coming soon',
                      onTap: () => _comingSoon(context, 'Passcode'),
                    ),
                    ListRow(
                      icon: CupertinoIcons.money_dollar_circle,
                      title: 'Main Currency Setting',
                      subtitle: _currencyLabel(
                        ref
                            .watch(currentWorkspaceProvider)
                            .valueOrNull
                            ?.currencyCode,
                      ),
                      onTap: () => context.push(AppRoutes.mainCurrency),
                    ),
                    ListRow(
                      icon: CupertinoIcons.person_3,
                      title: 'Members',
                      onTap: () => context.push(AppRoutes.members),
                    ),
                    ListRow(
                      icon: CupertinoIcons.bell,
                      title: 'Alarm Setting',
                      trailing: const _ComingSoonBadge(),
                      trailingLabel: 'Coming soon',
                      onTap: () => _comingSoon(context, 'Alarm'),
                    ),
                    ListRow(
                      icon: CupertinoIcons.paintbrush,
                      title: 'Style',
                      onTap: () => context.push(AppRoutes.style),
                    ),
                    ListRow(
                      icon: CupertinoIcons.rocket,
                      title: 'Application Icon',
                      trailing: const _ComingSoonBadge(),
                      trailingLabel: 'Coming soon',
                      onTap: () => _comingSoon(context, 'Application Icon'),
                    ),
                    ListRow(
                      icon: CupertinoIcons.globe,
                      title: 'Language Setting',
                      trailing: const _ComingSoonBadge(),
                      trailingLabel: 'Coming soon',
                      onTap: () => _comingSoon(context, 'Language'),
                    ),
                    ListRow(
                      icon: CupertinoIcons.paperplane,
                      title: 'Telegram',
                      onTap: () => context.push(AppRoutes.telegram),
                    ),
                    const _AddPasskeyRow(),
                    ListRow(
                      icon: CupertinoIcons.shield,
                      title: 'Privacy Policy',
                      onTap: () async => launchUrl(
                        Uri.parse(privacyPolicyUrl(ref.read(envProvider))),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    ListRow(
                      icon: CupertinoIcons.chat_bubble_text,
                      title: 'Send Feedback',
                      onTap: () => context.push(AppRoutes.feedbackForm),
                    ),
                    const SizedBox(height: 8),
                    ListRow(
                      icon: CupertinoIcons.square_arrow_right,
                      title: 'Log out',
                      onTap: () async => _confirmLogout(context, ref),
                    ),
                    ListRow(
                      icon: CupertinoIcons.trash_fill,
                      title: 'Delete Account',
                      onTap: () async => _confirmDeleteAccount(context, ref),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "IDR(Rp)", as the old row read.
  static String? _currencyLabel(String? code) {
    if (code == null || code.isEmpty) return null;
    final info = CurrencyCatalog.all.where((c) => c.code == code).firstOrNull;
    return info == null ? code : '$code(${info.symbol})';
  }

  void _comingSoon(BuildContext context, String label) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label — coming soon')));
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    // Logging out wipes the offline store, queue included.
    final unsent = await ref.read(appDatabaseProvider).unsentCount();
    if (!context.mounted) return;
    final confirm = await showConfirmDialog(
      context,
      title: 'Log out',
      message: unsent == 0
          ? 'You will need to sign in again to use the app.'
          : '$unsent unsent ${unsent == 1 ? 'change' : 'changes'} on this '
                'device will be discarded. You will need to sign in again '
                'to use the app.',
      confirmLabel: 'Log out',
      isDestructive: unsent > 0,
    );
    if (!confirm) return;
    await ref.read(sessionControllerProvider.notifier).clear();
  }

  Future<void> _confirmDeleteAccount(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirm = await showConfirmDialog(
      context,
      title: 'Delete Account',
      message:
          'This permanently erases your account data. This cannot be undone.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirm) return;
    final result = await ref.read(usersRepositoryProvider).deleteAccount();
    if (!context.mounted) return;
    final error = result.fold((_) => null, (error) => error);
    if (error == null) {
      await ref.read(sessionControllerProvider.notifier).clear();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

/// Shown only where passkeys work on this device (MOB-9).
class _AddPasskeyRow extends ConsumerWidget {
  const _AddPasskeyRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.watch(passkeyViewModelProvider);
    if (!vm.supported) return const SizedBox.shrink();
    return ListRow(
      icon: CupertinoIcons.lock_shield,
      title: 'Add a passkey',
      subtitle: 'Sign in with Face ID or Touch ID',
      onTap: () async {
        if (vm.running) return;
        final added = await vm.add();
        if (!context.mounted) return;
        final message = added ? 'Passkey added.' : vm.error;
        if (message == null) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      },
    );
  }
}

/// Small muted pill marking a settings entry that isn't built yet.
class _ComingSoonBadge extends StatelessWidget {
  const _ComingSoonBadge();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      color: palette.border.withValues(alpha: 0.6),
      child: Text(
        'Coming soon',
        style: OewangFonts.sans(
          color: palette.mutedForeground,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 48,
      child: Center(
        child: Text(
          'Settings',
          style: OewangFonts.sans(
            color: palette.foreground,
            fontSize: 17,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
