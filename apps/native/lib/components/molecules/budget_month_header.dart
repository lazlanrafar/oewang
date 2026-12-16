import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/money_text.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/budget_status.dart';

/// How much of [month] has passed on [now], for the Budget "Today" marker:
/// all of a past month, none (null) of a month still to come.
double? monthElapsed(DateTime month, DateTime now) {
  final viewed = DateTime(month.year, month.month);
  final current = DateTime(now.year, now.month);
  if (viewed.isAfter(current)) return null;
  if (viewed.isBefore(current)) return 1;
  return now.day / DateTime(now.year, now.month + 1, 0).day;
}

/// A month's budget at a glance: what is left, the spent bar with a "Today"
/// marker, and budget / spent / remaining under it. Shared by the Stats
/// Budget tab and Budget Setting so both read the same. [trailing] sits
/// beside the remaining figure (Stats links to Budget Setting there).
class BudgetMonthHeader extends StatelessWidget {
  const BudgetMonthHeader({
    required this.month,
    required this.totals,
    this.trailing,
    super.key,
  });

  final DateTime month;
  final BudgetTotals totals;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final remaining = totals.remaining;
    // A bar length from the API's percent, not money.
    final spentFrac = (totals.percent / 100).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Remaining (Monthly)',
                      style: OewangFonts.sans(
                        color: palette.mutedForeground,
                        fontSize: OewangFonts.footnote,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Shrinks to one line: wrapping split "-Rp" from a long
                    // amount.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: MoneyText(
                        amount: remaining,
                        color: palette.foreground,
                        fontSize: OewangFonts.displayLarge,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing case final trailing?) ...[
                const SizedBox(width: 12),
                trailing,
              ],
            ],
          ),
          const SizedBox(height: 20),
          BudgetBar(
            label: 'Monthly',
            fraction: spentFrac,
            todayFraction: monthElapsed(month, DateTime.now()),
            percent: totals.percent,
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 8,
            children: [
              for (final (money, color, alignment) in [
                (totals.totalBudget, palette.foreground, Alignment.centerLeft),
                (totals.totalSpent, OewangColors.blue, Alignment.center),
                (remaining, palette.foreground, Alignment.centerRight),
              ])
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: alignment,
                    child: MoneyText(
                      amount: money,
                      color: color,
                      fontSize: OewangFonts.body,
                      showSymbol: false,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The grey track with a coral spent fill, an optional "Today" marker bubble,
/// and the percent. [fraction] is geometry from the API's percent (D89).
class BudgetBar extends StatelessWidget {
  const BudgetBar({
    required this.fraction,
    required this.percent,
    this.label,
    this.todayFraction,
    super.key,
  });

  /// The muted caption on the left; null for a bar under a row's own title.
  final String? label;
  final double fraction;
  final int percent;

  /// Null hides the "Today" marker (a month still to come, or a row).
  final double? todayFraction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        if (label case final label?)
          SizedBox(
            width: 60,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OewangFonts.sans(
                color: palette.mutedForeground,
                fontSize: OewangFonts.footnote,
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => SizedBox(
              height: 28,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Track + spent fill.
                  Positioned.fill(
                    top: 10,
                    child: Container(
                      color: palette.muted,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: fraction,
                        child: Container(color: OewangColors.coral),
                      ),
                    ),
                  ),
                  // "Today" bubble pinned at the elapsed fraction.
                  if (todayFraction case final frac?)
                    Positioned(
                      left: (c.maxWidth * frac - 22).clamp(
                        0.0,
                        c.maxWidth - 44,
                      ),
                      top: -2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        color: palette.mutedForeground,
                        child: Text(
                          'Today',
                          style: OewangFonts.sans(
                            color: palette.background,
                            fontSize: OewangFonts.caption,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        // Grows past 44pt when far over budget ("12359%").
        Container(
          constraints: const BoxConstraints(minWidth: 44),
          padding: const EdgeInsets.only(left: 8),
          child: Text(
            '$percent%',
            maxLines: 1,
            textAlign: TextAlign.right,
            style: OewangFonts.sans(color: palette.foreground),
          ),
        ),
      ],
    );
  }
}
