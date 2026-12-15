import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/transaction.dart';

/// Income / Expense / Transfer selector for the transaction form, drawn like
/// the Stats screen's Stats / Budget / Note pills: one card-coloured track
/// with the selected type filled in the primary colour.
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(2),
        color: palette.card,
        child: Row(
          children: [
            for (final (type, label) in _types)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: type == selected,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(type),
                    child: Container(
                      height: 32,
                      alignment: Alignment.center,
                      color: type == selected
                          ? palette.primary
                          : Colors.transparent,
                      child: Text(
                        label,
                        style: OewangFonts.sans(
                          color: type == selected
                              ? palette.primaryForeground
                              : palette.mutedForeground,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
