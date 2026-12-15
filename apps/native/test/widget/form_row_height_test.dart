import 'package:decimal/decimal.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/core/theme/app_theme.dart';

const _row = FormFieldRow.minRowHeight;

Future<void> _pump(WidgetTester tester, List<Widget> children) =>
    tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: FormDrawerHost(child: ListView(children: children)),
          ),
        ),
      ),
    );

/// The drawn field (where the underline or box is painted), not the row.
double _field(WidgetTester tester, String key) => tester
    .getSize(
      find.descendant(
        of: find.byKey(Key(key)),
        matching: find.byType(InputDecorator),
      ),
    )
    .height;

void main() {
  testWidgets('every form row is 44pt, whatever it holds', (tester) async {
    await _pump(tester, [
      // A select row (Group, Account, Category).
      Input(
        key: const Key('select'),
        context: InputContext.select,
        label: 'Group',
        placeholder: 'Choose',
        entity: EntitySelect<String>(
          value: 'Cash',
          items: const ['Cash'],
          labelOf: (s) => s,
          idOf: (s) => s,
          onSelected: (_) {},
        ),
      ),
      // A select row with a trailing button (the debt form's "New").
      Input(
        key: const Key('trailing'),
        context: InputContext.select,
        label: 'Contact',
        placeholder: 'Choose',
        trailing: TextButton(onPressed: () {}, child: const Text('New')),
        entity: EntitySelect<String>(
          value: null,
          items: const ['Budi'],
          labelOf: (s) => s,
          idOf: (s) => s,
          onSelected: (_) {},
        ),
      ),
      // A text row (Name).
      const FormFieldRow(key: Key('text'), label: 'Name', child: Input()),
      // An amount row (the keypad panel).
      Input(
        key: const Key('amount'),
        context: InputContext.amount,
        label: 'Amount',
        amount: Decimal.zero,
        onAmountChanged: (_) {},
        currency: 'IDR',
      ),
      // A chip row taller than a line of text (the account form's Currency).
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
      Button(key: const Key('button'), label: 'Save', onPressed: () {}),
    ]);

    for (final key in ['select', 'trailing', 'text', 'amount', 'chips']) {
      expect(tester.getSize(find.byKey(Key(key))).height, _row, reason: key);
    }
    expect(tester.getSize(find.byKey(const Key('button'))).height, _row);
  });

  testWidgets('every text field draws 44pt, focused or not', (tester) async {
    final note = FocusNode();
    addTearDown(note.dispose);
    await _pump(tester, [
      for (final v in InputVariant.values)
        Input(key: Key('$v'), variant: v, hintText: 'x'),
      // Login's password, with its show/hide button.
      const Input(
        key: Key('password'),
        variant: InputVariant.outlined,
        obscureText: true,
      ),
      const Input(
        key: Key('search'),
        variant: InputVariant.filled,
        leadingIcon: CupertinoIcons.search,
        hintText: 'Search',
      ),
      // The transaction form's Note: its clear button shows only while
      // focused, and used to make the field grow on focus.
      FormFieldRow(
        label: 'Note',
        child: Input(key: const Key('note'), clearable: true, focusNode: note),
      ),
    ]);

    for (final key in [
      for (final v in InputVariant.values) '$v',
      'password',
      'search',
      'note',
    ]) {
      expect(_field(tester, key), _row, reason: key);
    }

    note.requestFocus();
    await tester.pump();
    expect(find.byTooltip('Clear'), findsOneWidget);
    expect(_field(tester, 'note'), _row, reason: 'note, focused');
  });
}
