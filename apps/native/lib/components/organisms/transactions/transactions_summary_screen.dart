import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/money_text.dart';
import 'package:oewang/components/organisms/transactions/transactions_month_controller.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/budget_status.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/wallet.dart';

/// IMG_1829 — account-group expense card + Budget progress + Export CTA.
class TransactionsSummaryScreen extends ConsumerWidget {
  const TransactionsSummaryScreen({required this.month, super.key});

  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(monthTransactionsProvider(month));
    final wallets = ref.watch(_walletsSummaryProvider);
    final budgets = ref.watch(_budgetTotalsProvider(month));

    return async.when(
      data: (txs) => wallets.when(
        data: (ws) => budgets.when(
          data: (b) => _SummaryBody(transactions: txs, wallets: ws, budgets: b),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: _ErrorText(message: e.toString())),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: _ErrorText(message: e.toString())),
      ),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: _ErrorText(message: e.toString())),
    );
  }
}

final _walletsSummaryProvider = FutureProvider.autoDispose<List<Wallet>>((
  ref,
) async {
  final repo = ref.watch(walletsRepositoryProvider);
  final res = await repo.list();
  return res.fold((w) => w, (e) => throw e);
});

/// Per-month budget status. Updates whenever the active Trans-tab month
/// changes (Stats + Trans share the same `monthControllerProvider`).
final _budgetTotalsProvider = FutureProvider.autoDispose
    .family<BudgetTotals, DateTime>((ref, month) async {
      ref.watch(transactionsRevisionProvider);
      final res = await ref
          .watch(budgetsRepositoryProvider)
          .status(month: month.month, year: month.year);
      return res.fold((m) => m.totals, (e) => throw e);
    });

class _ErrorText extends StatelessWidget {
  const _ErrorText({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: OewangFonts.sans(color: OewangColors.coral),
    ),
  );
}

class _SummaryBody extends StatelessWidget {
  const _SummaryBody({
    required this.transactions,
    required this.wallets,
    required this.budgets,
  });

  final List<Transaction> transactions;
  final List<Wallet> wallets;
  final BudgetTotals budgets;

  @override
  Widget build(BuildContext context) {
    // shortcut: summed here (D27) because /v1/transactions/summary has no
    // per-wallet totals; switch to them once the API returns them.
    final byWallet = <String, Money>{};
    for (final t in transactions) {
      if (!t.isExpense) continue;
      // One wallet, one currency: the wallet's own figures add exactly.
      byWallet[t.walletId] =
          (byWallet[t.walletId] ?? Money.zero(currency: t.amount.currency)) +
          t.amount;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _AccountsCard(byWallet: byWallet, wallets: wallets),
        const SizedBox(height: 24),
        _BudgetCard(totals: budgets),
        const SizedBox(height: 24),
        _ExportCard(),
      ],
    );
  }
}

class _AccountsCard extends StatelessWidget {
  const _AccountsCard({required this.byWallet, required this.wallets});
  final Map<String, Money> byWallet;
  final List<Wallet> wallets;

  @override
  Widget build(BuildContext context) {
    final tx = Theme.of(context).extension<TransactionColors>()!;
    final palette = context.palette;
    final rows = <Widget>[];
    for (final w in wallets) {
      final m = byWallet[w.id];
      if (m == null || m.isZero) continue;
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Exp. (${w.name})',
                  style: OewangFonts.sans(color: palette.foreground),
                ),
              ),
              MoneyText(amount: m, color: tx.expense),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'No expenses recorded this month',
            style: OewangFonts.sans(color: palette.mutedForeground),
          ),
        ),
      );
    }

    return _Card(
      icon: CupertinoIcons.creditcard,
      title: 'Accounts',
      child: Column(children: rows),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({required this.totals});
  final BudgetTotals totals;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final percent = totals.percent;
    return _Card(
      icon: CupertinoIcons.chart_pie,
      title: 'Budget',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              SizedBox(
                height: 6,
                child: ColoredBox(
                  color: palette.muted,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: (percent / 100).clamp(0.0, 1.0),
                    child: const ColoredBox(color: OewangColors.coral),
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                top: -22,
                child: Center(child: _TodayChip()),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total Budget',
                    style: OewangFonts.sans(
                      color: palette.mutedForeground,
                      fontSize: OewangFonts.small,
                    ),
                  ),
                  Text(
                    totals.totalBudget.format(),
                    style: OewangFonts.currency(
                      color: palette.foreground,
                      fontSize: OewangFonts.footnote,
                    ),
                  ),
                  Text(
                    'Spent ${totals.totalSpent.format()}',
                    style: OewangFonts.sans(
                      color: palette.mutedForeground,
                      fontSize: OewangFonts.caption,
                    ),
                  ),
                ],
              ),
              Text(
                '$percent%',
                style: OewangFonts.sans(
                  color: percent >= 100
                      ? OewangColors.coral
                      : palette.foreground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TodayChip extends StatelessWidget {
  const _TodayChip();
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      color: palette.muted,
      child: Text(
        'Today',
        style: OewangFonts.sans(
          color: palette.foreground,
          fontSize: OewangFonts.caption,
        ),
      ),
    );
  }
}

class _ExportCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.card,
      child: InkWell(
        onTap: () => ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Export to Excel coming in a later milestone'),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(border: Border.all(color: palette.border)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(CupertinoIcons.table, color: OewangColors.spreadsheet),
              const SizedBox(width: 8),
              Text(
                'Export data to Excel',
                style: OewangFonts.sans(
                  color: palette.foreground,
                  fontSize: OewangFonts.body,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.title, required this.child});

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: palette.foreground, size: 18),
            const SizedBox(width: 8),
            Text(
              title,
              style: OewangFonts.sans(
                color: palette.foreground,
                fontSize: OewangFonts.subtitle,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.card,
            border: Border.all(color: palette.border),
          ),
          child: child,
        ),
      ],
    );
  }
}
