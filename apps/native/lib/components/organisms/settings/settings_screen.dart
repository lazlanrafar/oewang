import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oewang/components/atoms/section_label.dart';
import 'package:oewang/components/molecules/confirm_dialog.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/password_dialog.dart';
import 'package:oewang/components/molecules/tab_header.dart';
import 'package:oewang/components/organisms/auth/auth_passkey_view_model.dart';
import 'package:oewang/components/organisms/settings/profile/settings_user_profile_header.dart';
import 'package:oewang/components/organisms/settings/workspace/settings_workspace_card.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/constants/legal_links.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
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
            const TabHeader(title: 'Settings'),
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
                    const SectionLabel('Money'),
                    ListRow(
                      icon: CupertinoIcons.creditcard,
                      title: 'Accounts',
                      subtitle: 'Groups, accounts, include in totals',
                      onTap: () => context.push(AppRoutes.accountsSettings),
                    ),
                    ListRow(
                      icon: CupertinoIcons.minus_circle,
                      title: 'Expense Categories',
                      onTap: () => context.push(AppRoutes.categoriesExpense),
                    ),
                    ListRow(
                      icon: CupertinoIcons.add_circled,
                      title: 'Income Categories',
                      onTap: () => context.push(AppRoutes.categoriesIncome),
                    ),
                    ListRow(
                      icon: CupertinoIcons.chart_pie,
                      title: 'Budget',
                      onTap: () => context.push(AppRoutes.budgetSettings),
                    ),
                    const SectionLabel('Tools'),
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
                    ListRow(
                      icon: CupertinoIcons.paperplane,
                      title: 'Telegram',
                      onTap: () => context.push(AppRoutes.telegram),
                    ),
                    const SectionLabel('Workspace'),
                    ListRow(
                      icon: CupertinoIcons.person_3,
                      title: 'Members',
                      onTap: () => context.push(AppRoutes.members),
                    ),
                    ListRow(
                      icon: CupertinoIcons.money_dollar_circle,
                      title: 'Main Currency',
                      value: _currencyLabel(
                        ref
                            .watch(currentWorkspaceProvider)
                            .valueOrNull
                            ?.currencyCode,
                      ),
                      onTap: () => context.push(AppRoutes.mainCurrency),
                    ),
                    const SectionLabel('Your account'),
                    ListRow(
                      icon: CupertinoIcons.bell,
                      title: 'Notifications',
                      onTap: () => context.push(AppRoutes.notifications),
                    ),
                    ListRow(
                      icon: CupertinoIcons.paintbrush,
                      title: 'Style',
                      onTap: () => context.push(AppRoutes.style),
                    ),
                    ListRow(
                      icon: CupertinoIcons.slider_horizontal_3,
                      title: 'Transactions',
                      subtitle: 'Week start, start tab, swipe action',
                      onTap: () => context.push(AppRoutes.transactionSettings),
                    ),
                    const _AddPasskeyRow(),
                    const SectionLabel('Support'),
                    ListRow(
                      icon: CupertinoIcons.chat_bubble_text,
                      title: 'Send Feedback',
                      onTap: () => context.push(AppRoutes.feedbackForm),
                    ),
                    ListRow(
                      icon: CupertinoIcons.doc_text,
                      title: 'Privacy Policy',
                      trailing: Icon(
                        CupertinoIcons.arrow_up_right,
                        size: 16,
                        color: palette.mutedForeground,
                      ),
                      trailingLabel: 'Opens in the browser',
                      onTap: () async => launchUrl(
                        Uri.parse(privacyPolicyUrl),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ListRow(
                      icon: CupertinoIcons.square_arrow_right,
                      title: 'Log out',
                      onTap: () async => _confirmLogout(context, ref),
                    ),
                    // Set apart, and the only red row: it cannot be undone.
                    const SizedBox(height: 24),
                    ListRow(
                      icon: CupertinoIcons.trash,
                      title: 'Delete Account',
                      destructive: true,
                      onTap: () => context.push(AppRoutes.deleteAccount),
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

  /// "IDR (Rp)".
  static String? _currencyLabel(String? code) {
    if (code == null || code.isEmpty) return null;
    final info = CurrencyCatalog.all.where((c) => c.code == code).firstOrNull;
    return info == null ? code : '$code (${info.symbol})';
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
        // Asked before the ceremony starts: a refused password uses it up.
        final password = await showPasswordDialog(
          context,
          title: 'Add a passkey',
          message:
              'Enter your current password. Face ID or Touch ID '
              'comes next.',
          confirmLabel: 'Continue',
        );
        if (password == null) return;
        final added = await vm.add(password);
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
