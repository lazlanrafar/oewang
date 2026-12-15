import 'package:flutter/material.dart';
import 'package:oewang/components/molecules/totals_row.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/domain/models/money.dart';

/// Income / Exp. / Total roll-up row shown above every Trans. sub-tab.
class TransactionsSummaryRow extends StatelessWidget {
  const TransactionsSummaryRow({
    required this.income,
    required this.expense,
    super.key,
  });

  final Money income;
  final Money expense;

  @override
  Widget build(BuildContext context) {
    final tx = Theme.of(context).extension<TransactionColors>()!;
    final palette = context.palette;
    final total = income - expense;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        child: TotalsRow(
          cells: [
            (label: 'Income', amount: income, color: tx.income),
            (label: 'Exp.', amount: expense, color: tx.expense),
            (label: 'Total', amount: total, color: palette.foreground),
          ],
        ),
      ),
    );
  }
}
