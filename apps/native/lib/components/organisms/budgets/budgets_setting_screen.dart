import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:oewang/components/molecules/budget_month_header.dart';
import 'package:oewang/components/molecules/confirm_dialog.dart';
import 'package:oewang/components/molecules/empty_state.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/molecules/pull_to_refresh.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/format/amount_format.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/budget_status.dart';
import 'package:oewang/domain/models/money.dart';

/// Keyed by the month shown; null is the API's default, this month.
final _budgetsProvider = FutureProvider.autoDispose
    .family<BudgetMonth, DateTime?>((ref, month) async {
      ref.watch(budgetsRevisionProvider);
      final res = await ref
          .watch(budgetsRepositoryProvider)
          .status(month: month?.month, year: month?.year);
      return res.fold((m) => m, (_) => BudgetMonth.empty());
    });

/// Budget Setting — list of per-category monthly budgets with create / edit /
/// swipe-to-delete, under the same month header as the Stats Budget tab.
class BudgetSettingScreen extends ConsumerWidget {
  const BudgetSettingScreen({super.key, this.month});

  /// `YYYY-MM` from a tapped budget push (`?month=`, PUSH-5); null or
  /// malformed shows this month.
  final String? month;

  DateTime? get _month {
    final m = month;
    if (m == null || !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(m)) {
      return null;
    }
    return DateTime.parse('$m-01');
  }

  void _bump(WidgetRef ref) =>
      ref.read(budgetsRevisionProvider.notifier).bump();

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final saved = await context.push<bool>(AppRoutes.budgetForm);
    if (saved ?? false) _bump(ref);
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    BudgetStatus b,
  ) async {
    final saved = await context.push<bool>(
      AppRoutes.budgetEditFor(b.id),
      extra: b,
    );
    if (saved ?? false) _bump(ref);
  }

  Future<bool> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    BudgetStatus b,
  ) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete budget',
      message: 'Remove the budget for "${b.categoryName}"?',
    );
    if (!ok) return false;
    final res = await ref.read(budgetsRepositoryProvider).delete(b.id);
    return res.fold((_) {
      _bump(ref);
      return true;
    }, (_) => false);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = _month;
    final async = ref.watch(_budgetsProvider(shown));
    final canWrite = ref.watch(canWriteProvider);
    final palette = context.palette;
    final now = DateTime.now();

    return Scaffold(
      appBar: PageAppBar(
        title: shown == null
            ? 'Budget'
            : 'Budget, ${DateFormat('MMM yyyy').format(shown)}',
        backLabel: 'Settings',
        actions: [
          if (canWrite)
            IconButton(
              onPressed: () => _add(context, ref),
              icon: Icon(CupertinoIcons.add, color: palette.foreground),
            ),
        ],
      ),
      body: SafeArea(
        child: PullToRefresh(
          onRefresh: () => ref.refresh(_budgetsProvider(shown).future),
          child: async.when(
            data: (month) {
              final budgets = month.budgets;
              if (budgets.isEmpty) {
                return EmptyState(
                  title: 'No budgets set',
                  message: 'Start tracking your spending by creating a budget.',
                  actionLabel: 'Create Budget',
                  onAction: canWrite ? () => _add(context, ref) : null,
                );
              }
              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  BudgetMonthHeader(
                    month: shown ?? DateTime(now.year, now.month),
                    totals: month.totals,
                  ),
                  Container(height: 8, color: palette.muted),
                  for (final b in budgets)
                    if (!canWrite)
                      _BudgetRow(budget: b)
                    else
                      Dismissible(
                        key: ValueKey(b.id),
                        direction: DismissDirection.endToStart,
                        confirmDismiss: (_) => _confirmDelete(context, ref, b),
                        background: Container(
                          color: OewangColors.coral,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: const Icon(
                            CupertinoIcons.trash_fill,
                            color: OewangColors.onFill,
                          ),
                        ),
                        child: _BudgetRow(
                          budget: b,
                          onTap: () => _edit(context, ref, b),
                        ),
                      ),
                ],
              );
            },
            loading: () =>
                const Center(child: CircularProgressIndicator.adaptive()),
            error: (e, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  e.toString(),
                  textAlign: TextAlign.center,
                  style: OewangFonts.sans(color: OewangColors.coral),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One category's budget, read like the Stats Budget tab: the category and
/// its budget, the spent bar, then spent and what is left in the same figures
/// and colours as the header.
class _BudgetRow extends StatelessWidget {
  const _BudgetRow({required this.budget, this.onTap});
  final BudgetStatus budget;

  /// Null for a member, who reads the budget and cannot edit it (MOB-5).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    String figure(Money m) => AmountFormat.number(m.amount, decimals: 2);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: palette.background,
          border: Border(bottom: BorderSide(color: palette.border)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    budget.categoryName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OewangFonts.sans(color: palette.foreground),
                  ),
                ),
                Text(
                  figure(budget.amount),
                  style: OewangFonts.currency(color: palette.foreground),
                ),
              ],
            ),
            BudgetBar(
              fraction: (budget.percentage / 100).clamp(0.0, 1.0),
              percent: budget.percentage,
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    figure(budget.spent),
                    style: OewangFonts.currency(
                      color: OewangColors.blue,
                      fontSize: OewangFonts.footnote,
                    ),
                  ),
                ),
                Text(
                  figure(budget.remaining),
                  style: OewangFonts.currency(
                    color: palette.mutedForeground,
                    fontSize: OewangFonts.footnote,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
