import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/core/theme/app_theme.dart';

void main() {
  testWidgets('the keyboard takes over from a panel without a header', (
    tester,
  ) async {
    late BuildContext inner;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: FormDrawerHost(
              child: Builder(
                builder: (context) {
                  inner = context;
                  return const Column(
                    children: [
                      FormFieldRow(
                        label: 'Note',
                        child: Input(variant: InputVariant.underline),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    openAmountDrawer(
      inner,
      id: 'Amount',
      initial: Decimal.zero,
      onChanged: (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('OK'), findsOneWidget);

    await tester.tap(find.byType(EditableText));
    await tester.pump();
    // The panel waits for the keyboard to cover it instead of vanishing.
    expect(find.text('OK'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('OK'), findsNothing);
    // The keyboard wears no header: the row's label shows once, and no
    // close button rides the keyboard.
    expect(find.text('Note'), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing);
  });
}
