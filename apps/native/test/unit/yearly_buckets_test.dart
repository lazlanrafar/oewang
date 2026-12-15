import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/transactions/transactions_yearly_buckets.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/transaction.dart';

void main() {
  group('bucketsForMonth', () {
    test('splits Jan 2026 into Sunday-aligned weekly buckets', () {
      final buckets = bucketsForMonth(
        DateTime(2026),
        const <Transaction>[],
        currency: 'IDR',
      );
      // Jan 1 2026 is a Thursday; the first Sunday on/before is Dec 28 2025.
      // Last day is Jan 31 (Sat). So we should have 5 full weeks ending Jan 31.
      expect(buckets.length, 5);
      // Newest first.
      expect(buckets.first.start, DateTime(2026, 1, 25));
      expect(buckets.first.end, DateTime(2026, 1, 31));
      expect(buckets.last.start, DateTime(2025, 12, 28));
    });

    // Meaningful under a DST zone, e.g. TZ=Europe/Berlin (clocks change on
    // 25 Oct 2026); in any zone every bucket must start on a midnight.
    test('weeks across a DST change stay on midnight, each day once', () {
      final buckets = bucketsForMonth(
        DateTime(2026, 10),
        const <Transaction>[],
        currency: 'IDR',
      ).reversed.toList();
      expect(buckets.map((b) => b.start).toList(), [
        DateTime(2026, 9, 27),
        DateTime(2026, 10, 4),
        DateTime(2026, 10, 11),
        DateTime(2026, 10, 18),
        DateTime(2026, 10, 25),
      ]);
      expect(buckets.last.end, DateTime(2026, 10, 31));
    });

    test('aggregates income + expense into the right bucket', () {
      final txs = <Transaction>[
        Transaction(
          id: 'a',
          type: TransactionType.expense,
          amount: Money(amount: Decimal.fromInt(100)),
          date: DateTime(2026, 1, 5), // Mon — week of 04→10
          walletId: 'w',
        ),
        Transaction(
          id: 'b',
          type: TransactionType.income,
          amount: Money(amount: Decimal.fromInt(250)),
          date: DateTime(2026, 1, 11), // Sun — week of 11→17
          walletId: 'w',
        ),
      ];
      final buckets = bucketsForMonth(DateTime(2026), txs, currency: 'IDR');
      final weekOf05 = buckets.firstWhere(
        (b) => b.start == DateTime(2026, 1, 4),
      );
      final weekOf11 = buckets.firstWhere(
        (b) => b.start == DateTime(2026, 1, 11),
      );
      expect(weekOf05.expense.amount, Decimal.fromInt(100));
      expect(weekOf11.income.amount, Decimal.fromInt(250));
    });
  });

  group('isCurrentWeek', () {
    test('returns true when `now` falls between start and end', () {
      final bucket = WeeklyBucket(
        start: DateTime(2026, 1, 4),
        end: DateTime(2026, 1, 10),
        income: Money(amount: Decimal.fromInt(0)),
        expense: Money(amount: Decimal.fromInt(0)),
      );
      expect(isCurrentWeek(bucket, now: DateTime(2026, 1, 7)), isTrue);
      expect(isCurrentWeek(bucket, now: DateTime(2026, 1, 11)), isFalse);
    });
  });
}
