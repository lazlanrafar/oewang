import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/transaction.dart';

/// Income / Expense / Transfer selector for the transaction form, in Money
/// Manager's shape: three separate outlined buttons. The selected one takes
/// its type's colour (income, expense) for border and text; the others are
/// muted.
class SegmentedPillTabs extends StatelessWidget {
  const SegmentedPillTabs({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final TransactionType selected;
  final ValueChanged<TransactionType> onChanged;

  static const _types = [
    (TransactionType.income, 'Income'),
    (TransactionType.expense, 'Expense'),
    (TransactionType.transfer, 'Transfer'),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tx = Theme.of(context).extension<TransactionColors>()!;
    Color accent(TransactionType type) => switch (type) {
      TransactionType.income => tx.income,
      TransactionType.expense => tx.expense,
      _ => palette.foreground,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          for (final (i, (type, label)) in _types.indexed) ...[
            if (i > 0) const SizedBox(width: 7),
            Expanded(
              child: Semantics(
                button: true,
                selected: type == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(type),
                  child: Container(
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: type == selected
                          ? palette.background
                          : palette.muted,
                      border: Border.all(
                        color: type == selected ? accent(type) : palette.border,
                      ),
                    ),
                    child: Text(
                      label,
                      style: OewangFonts.sans(
                        fontSize: 14,
                        color: type == selected
                            ? accent(type)
                            : palette.mutedForeground,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
