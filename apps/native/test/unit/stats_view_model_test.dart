import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/stats/stats_view_model.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/overview.dart';
import 'package:oewang/domain/models/transaction.dart';

void main() {
  group('MOB-4 slicesFrom', () {
    test("keeps the API's order, totals and shares, and names Other", () {
      final slices = slicesFrom([
        CategoryShare(
          id: 'cat-rent',
          name: 'Rent',
          total: Money(amount: Decimal.fromInt(1800000)),
          sharePercent: Decimal.parse('92.19'),
        ),
        CategoryShare(
          other: true,
          total: Money(amount: Decimal.fromInt(152500)),
          sharePercent: Decimal.parse('7.81'),
        ),
        CategoryShare(total: Money(amount: Decimal.zero)),
      ]);
      expect(slices.map((s) => s.label), ['Rent', 'Other', 'Uncategorized']);
      expect(slices.first.amount.amount, Decimal.fromInt(1800000));
      expect(slices.first.percent.round(), 92);
      // No share from the API draws as an empty slice, never a guess.
      expect(slices.last.percent, 0);
    });
  });

  group('OEW-154 the Note tab reads by_note', () {
    final summary = TransactionsSummary.fromJson(const {
      'currency_code': 'IDR',
      'by_type': [
        {'type': 'expense', 'total': '70000.0000'},
      ],
      'by_wallet': [
        {
          'wallet_id': 'w-usd',
          'wallet_name': 'Wise',
          'currency_code': 'USD',
          'type': 'expense',
          'total': '160000.0000',
          'amount': '10.50',
          'count': 1,
        },
      ],
      'by_note': [
        {'note': 'Lunch', 'type': 'expense', 'total': '70000', 'count': 2},
        {'note': '', 'type': 'expense', 'total': '5000', 'count': 1},
        {'note': 'Salary', 'type': 'income', 'total': '9000000', 'count': 1},
      ],
    });

    test('parses the API rows as decimals, never doubles', () {
      final w = summary.byWallet.single;
      expect(w.walletName, 'Wise');
      expect(w.amount.amount, Decimal.parse('10.50'));
      expect(w.amount.currency, 'USD');
      expect(w.total.currency, 'IDR');
      expect(summary.byNote.first.total.amount, Decimal.fromInt(70000));
    });

    test('keeps one mode, in the API order, blank note included', () {
      final expense = notesFor(summary.byNote, incomeMode: false);
      expect(expense.map((n) => n.note), ['Lunch', '']);
      expect(expense.first.count, 2);
      expect(notesFor(summary.byNote, incomeMode: true).single.note, 'Salary');
    });

    test('survives the offline cache round trip', () {
      expect(TransactionsSummary.fromJson(summary.toJson()), summary);
    });
  });
}
