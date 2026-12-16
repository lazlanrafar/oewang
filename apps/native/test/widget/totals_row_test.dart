import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/totals_row.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/domain/models/money.dart';

void main() {
  testWidgets('long totals fit a small phone without overflowing', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(640, 1136)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Money m(String v) => Money(amount: Decimal.parse(v), currency: 'IDR');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: TotalsRow(
            cells: [
              (label: 'Income', amount: m('500000000'), color: Colors.blue),
              (label: 'Exp.', amount: m('9123190000'), color: Colors.red),
              (label: 'Total', amount: m('-8623190000'), color: Colors.black),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Total'), findsOneWidget);
    // No currency symbol, and the sign stays.
    expect(find.text('-8.623.190.000,00'), findsOneWidget);
  });
}
