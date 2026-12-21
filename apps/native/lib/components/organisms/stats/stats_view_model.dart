import 'package:flutter/foundation.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/overview.dart';
import 'package:oewang/domain/models/transaction.dart';

/// Single slice rendered by [StatsScreen]: emoji + category + amount + %.
@immutable
class StatsSlice {
  const StatsSlice({
    required this.categoryId,
    required this.label,
    required this.amount,
    required this.percent,
  });

  final String? categoryId;
  final String label;
  final Money amount;

  /// 0–100 (capped at 100).
  final double percent;
}

/// The API's category breakdown as chart slices, in the API's order (largest
/// first, "Other" last). Every amount and share is the API's (D27).
List<StatsSlice> slicesFrom(List<CategoryShare> shares) => [
  for (final c in shares)
    StatsSlice(
      categoryId: c.id,
      label: c.label,
      amount: c.total,
      // A share for drawing the chart, not money: a double is fine here.
      percent: (c.sharePercent?.toDouble() ?? 0).clamp(0, 100).toDouble(),
    ),
];

/// The Note tab's rows for one mode, in the API's order (count, then
/// total, largest first). No-name transactions are the `note: ""` row.
List<NoteTotal> notesFor(List<NoteTotal> byNote, {required bool incomeMode}) =>
    [
      for (final n in byNote)
        if (n.type == (incomeMode ? 'income' : 'expense')) n,
    ];
