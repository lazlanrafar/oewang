import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/money_text.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/money.dart';

/// One labelled amount in a [TotalsRow]. A null [amount] shows a dash.
typedef TotalsCell = ({String label, Money? amount, Color color});

/// Money Manager's totals line (Income / Exp. / Total, Assets /
/// Liabilities / Total, Owed / Owe / Net): equal columns, no dividers, no
/// currency symbol (totals are always in the workspace currency), and an
/// amount that shrinks to fit its column rather than wrapping.
class TotalsRow extends StatelessWidget {
  const TotalsRow({required this.cells, super.key});

  final List<TotalsCell> cells;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        for (final c in cells)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                children: [
                  Text(
                    c.label,
                    maxLines: 1,
                    style: OewangFonts.sans(
                      color: palette.mutedForeground,
                      fontSize: OewangFonts.body,
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: c.amount == null
                        ? Text(
                            '-',
                            style: OewangFonts.sans(
                              color: palette.mutedForeground,
                            ),
                          )
                        : MoneyText(
                            amount: c.amount!,
                            color: c.color,
                            showSymbol: false,
                          ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
