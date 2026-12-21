import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/section_label.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_radius.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/transaction_settings.dart';

/// Settings → Transactions (OEW-153). Kept on this phone. The start tab is
/// read when the app opens, so a change shows on the next launch; the week
/// start and swipe action apply at once.
class TransactionSettingsScreen extends ConsumerWidget {
  const TransactionSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(transactionSettingsProvider).valueOrNull ??
        TransactionSettings.defaults();
    final ctl = ref.read(transactionSettingsProvider.notifier);
    void save(TransactionSettings next) => unawaited(ctl.set(next));
    final palette = context.palette;

    return Scaffold(
      appBar: const PageAppBar(title: 'Transactions', backLabel: 'Settings'),
      body: SafeArea(
        child: ListView(
          children: [
            const SectionLabel('Month start day'),
            const ListRow(title: '1st of the month', selected: true),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OewangSpacing.md,
                vertical: OewangSpacing.sm,
              ),
              child: Text(
                'Month totals come from the server by calendar month, so the '
                'month starts on the 1st.',
                style: OewangFonts.sans(
                  color: palette.mutedForeground,
                  fontSize: OewangFonts.small,
                ),
              ),
            ),
            const SectionLabel('Week start day'),
            for (final day in TransactionSettings.weekStartDays)
              ListRow(
                title: day,
                selected: settings.weeklyStartDay == day,
                onTap: () => save(settings.copyWith(weeklyStartDay: day)),
              ),
            const SectionLabel('Start tab'),
            for (final tab in TransactionSettings.startScreens)
              ListRow(
                title: tab,
                selected: settings.startScreen == tab,
                onTap: () => save(settings.copyWith(startScreen: tab)),
              ),
            const SectionLabel('Swipe action'),
            for (final action in TransactionSettings.swipeActions)
              ListRow(
                // 'Change Date' is the old app's stored value: a swipe on
                // the list moves to the next or previous month.
                title: action == 'Delete'
                    ? 'Delete a transaction (writers only)'
                    : 'Change the month',
                selected: settings.swipeAction == action,
                onTap: () => save(settings.copyWith(swipeAction: action)),
              ),
          ],
        ),
      ),
    );
  }
}
