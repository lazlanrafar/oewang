import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/budget_month_header.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/domain/models/budget_status.dart';
import 'package:oewang/domain/models/money.dart';

void main() {
  testWidgets('long amounts and percents stay on one line', (tester) async {
    tester.view
      ..physicalSize = const Size(640, 1136)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: BudgetMonthHeader(
            month: DateTime(2026, 12),
            totals: BudgetTotals(
              totalBudget: Money.parse('1500000'),
              totalSpent: Money.parse('185382444.06'),
              remaining: Money.parse('-183882444.06'),
              percent: 12359,
            ),
            trailing: const SizedBox(width: 140, height: 40),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    for (final text in [
      '-Rp 183.882.444,06',
      '1.500.000,00',
      '185.382.444,06',
      '-183.882.444,06',
      '12359%',
    ]) {
      final p = tester.renderObject<RenderBox>(find.text(text));
      final size = tester.widget<Text>(find.text(text)).style!.fontSize!;
      expect(p.size.height, lessThan(size * 2), reason: '$text wrapped');
    }
  });
}
