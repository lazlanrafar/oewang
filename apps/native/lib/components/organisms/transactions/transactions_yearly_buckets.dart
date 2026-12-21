import 'package:flutter/foundation.dart';
import 'package:oewang/components/organisms/transactions/transactions_month_controller.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/transaction_settings.dart';

@immutable
class WeeklyBucket {
  const WeeklyBucket({
    required this.start,
    required this.end,
    required this.income,
    required this.expense,
  });

  final DateTime start;
  final DateTime end;
  final Money income;
  final Money expense;

  Money get net => income - expense;
}

/// Splits the active month (IMG_1828) into the weekly ranges shown on the
/// screenshot. Each row is `dd/MM ~ dd/MM`, ordered most-recent first.
List<WeeklyBucket> bucketsForMonth(
  DateTime month,
  List<Transaction> txs, {
  required String currency,
  int firstWeekday = DateTime.sunday,
}) {
  final firstOfMonth = DateTime(month.year, month.month);
  final lastOfMonth = DateTime(month.year, month.month + 1, 0);

  // Each "week" starts on [firstWeekday] (Sunday unless set, OEW-153). Walk
  // the month from the first week start ≤ the 1st (so the first bucket spans
  // the prior month's tail) through the last week end ≥ the last day.
  // Calendar arithmetic, never Duration: a day across a DST change is 23 or
  // 25 hours, which would leave a bucket off midnight.
  final firstSunday = DateTime(
    month.year,
    month.month,
    1 - daysIntoWeek(firstOfMonth, firstWeekday),
  );
  final lastSaturday = DateTime(
    month.year,
    month.month,
    lastOfMonth.day + 6 - daysIntoWeek(lastOfMonth, firstWeekday),
  );

  final buckets = <WeeklyBucket>[];
  var start = firstSunday;
  while (!start.isAfter(lastSaturday)) {
    final end = DateTime(start.year, start.month, start.day + 6);
    final (:income, :expense) = sumByType(
      txs.where((t) => !t.date.isBefore(start) && !t.date.isAfter(end)),
      currency: currency,
    );
    buckets.add(
      WeeklyBucket(start: start, end: end, income: income, expense: expense),
    );
    start = DateTime(start.year, start.month, start.day + 7);
  }

  // Newest first, matching the IMG_1828 ordering.
  return buckets.reversed.toList();
}

bool isCurrentWeek(WeeklyBucket bucket, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  return !today.isBefore(bucket.start) && !today.isAfter(bucket.end);
}
