import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_date.dart';
import 'package:oewang/core/theme/app_theme.dart';

void main() {
  testWidgets(
    'D138 the taller calendar fades out into the keypad without overflowing',
    (tester) async {
      late BuildContext inner;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              // A home indicator, so the panel runs under the bottom inset.
              data: const MediaQueryData(
                size: Size(402, 874),
                padding: EdgeInsets.only(bottom: 34),
              ),
              child: Scaffold(
                resizeToAvoidBottomInset: false,
                body: FormDrawerHost(
                  child: Builder(
                    builder: (context) {
                      inner = context;
                      return const SizedBox.expand();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      openDateDrawer(
        inner,
        id: 'Date',
        initial: DateTime(2026, 12, 10),
        onSelected: (_) => openAmountDrawer(
          inner,
          id: 'Amount',
          initial: Decimal.zero,
          onChanged: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('3').first);
      // Mid-crossfade: both panels are on screen.
      await tester.pump(const Duration(milliseconds: 70));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.text('OK'), findsOneWidget);
    },
  );
}
