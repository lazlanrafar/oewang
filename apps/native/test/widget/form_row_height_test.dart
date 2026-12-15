import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/core/theme/app_theme.dart';

void main() {
  testWidgets('every underlined form row is the same height', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: FormDrawerHost(
              child: ListView(
                children: [
                  // A select row (Group, Account, Category).
                  Input(
                    key: const Key('select'),
                    context: InputContext.select,
                    label: 'Group',
                    variant: InputVariant.underline,
                    placeholder: 'Choose',
                    entity: EntitySelect<String>(
                      value: 'Cash',
                      items: const ['Cash'],
                      labelOf: (s) => s,
                      idOf: (s) => s,
                      onSelected: (_) {},
                    ),
                  ),
                  // A select row with a trailing button (the debt form's
                  // Contact, with "New"), whose 48pt minimum used to grow it.
                  Input(
                    key: const Key('trailing'),
                    context: InputContext.select,
                    label: 'Contact',
                    variant: InputVariant.underline,
                    placeholder: 'Choose',
                    trailing: TextButton(
                      onPressed: () {},
                      child: const Text('New'),
                    ),
                    entity: EntitySelect<String>(
                      value: null,
                      items: const ['Budi'],
                      labelOf: (s) => s,
                      idOf: (s) => s,
                      onSelected: (_) {},
                    ),
                  ),
                  // A text row (Name, Note).
                  const FormFieldRow(
                    key: Key('text'),
                    label: 'Name',
                    child: Input(variant: InputVariant.underline),
                  ),
                  // An amount row (the keypad panel).
                  Input(
                    key: const Key('amount'),
                    context: InputContext.amount,
                    label: 'Amount',
                    variant: InputVariant.underline,
                    amount: Decimal.zero,
                    onAmountChanged: (_) {},
                    currency: 'IDR',
                  ),
                  // A chip row taller than a line of text (the account
                  // form's Currency), which used to make its row taller.
                  FormFieldRow(
                    key: const Key('chips'),
                    label: 'Currency',
                    underline: true,
                    child: Container(
                      height: 30,
                      width: 60,
                      decoration: BoxDecoration(border: Border.all()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    for (final key in ['select', 'trailing', 'text', 'amount', 'chips']) {
      expect(
        tester.getSize(find.byKey(Key(key))).height,
        FormFieldRow.minRowHeight,
        reason: key,
      );
    }
  });
}
