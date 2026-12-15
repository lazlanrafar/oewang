import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/organisms/debts/debts_form_screen.dart';
import 'package:oewang/components/organisms/settings/currency/settings_currency_picker_screen.dart';
import 'package:oewang/components/organisms/wallets/wallets_account_form_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/data/repositories/contacts_repository.dart';
import 'package:oewang/data/repositories/debts_repository.dart';
import 'package:oewang/data/repositories/wallet_groups_repository.dart';
import 'package:oewang/data/repositories/wallets_repository.dart';
import 'package:oewang/data/repositories/workspaces_repository.dart';
import 'package:oewang/data/repositories_fake/contacts_repository_fake.dart';
import 'package:oewang/data/repositories_fake/debts_repository_fake.dart';
import 'package:oewang/data/repositories_fake/wallet_groups_repository_fake.dart';
import 'package:oewang/data/repositories_fake/wallets_repository_fake.dart';
import 'package:oewang/data/repositories_fake/workspaces_repository_fake.dart';
import 'package:oewang/domain/models/contact.dart';
import 'package:oewang/domain/models/session.dart';

/// A signed-in owner, without the bootstrap's network call.
class _Owner extends SessionController {
  @override
  AsyncValue<Session?> build() =>
      const AsyncData(Session(userId: 'u', workspaceId: 'ws', role: 'owner'));
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  // A tall phone, so the form's Save is built under an open panel.
  tester.view
    ..physicalSize = const Size(1179, 3600)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_Owner.new),
        walletsRepositoryProvider.overrideWith(
          (ref) => WalletsRepositoryFake() as WalletsRepository,
        ),
        walletGroupsRepositoryProvider.overrideWith(
          (ref) => WalletGroupsRepositoryFake() as WalletGroupsRepository,
        ),
        workspacesRepositoryProvider.overrideWith(
          (ref) => WorkspacesRepositoryFake() as WorkspacesRepository,
        ),
        contactsRepositoryProvider.overrideWith(
          (ref) =>
              ContactsRepositoryFake(
                    seed: const [Contact(id: 'c1', name: 'Budi')],
                  )
                  as ContactsRepository,
        ),
        debtsRepositoryProvider.overrideWith(
          (ref) => DebtsRepositoryFake() as DebtsRepository,
        ),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: home),
    ),
  );
  await tester.pumpAndSettle();
}

/// The Save button scrolls with the form: it is inside the ListView.
void _saveIsInTheForm(WidgetTester tester) => expect(
  find.descendant(of: find.byType(ListView), matching: find.byType(Button)),
  findsOneWidget,
);

void main() {
  testWidgets('a new account steps Group -> Name -> Amount', (tester) async {
    await _pump(tester, const AccountFormScreen());
    _saveIsInTheForm(tester);

    // Opened on its first field: the group grid.
    await tester.tap(find.text('Cash').last);
    await tester.pumpAndSettle();
    final name = tester.widget<EditableText>(find.byType(EditableText));
    expect(name.focusNode.hasFocus, isTrue);

    await tester.enterText(find.byType(EditableText), 'Wallet');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(AmountKeypad), findsOneWidget);
  });

  testWidgets('a new account can pick any currency', (tester) async {
    await _pump(tester, const AccountFormScreen());
    await tester.tap(find.text('Currency'));
    await tester.pumpAndSettle();
    expect(find.byType(CurrencyPickerScreen), findsOneWidget);
    await tester.enterText(find.byType(EditableText).last, 'USD');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('USD').last);
    await tester.pumpAndSettle();
    expect(find.byType(CurrencyPickerScreen), findsNothing);
    expect(find.textContaining('USD'), findsWidgets);
  });

  testWidgets('a new debt steps Contact -> Amount', (tester) async {
    await _pump(tester, const DebtFormScreen());
    _saveIsInTheForm(tester);

    await tester.tap(find.text('Budi').last);
    await tester.pumpAndSettle();
    expect(find.byType(AmountKeypad), findsOneWidget);
  });
}
