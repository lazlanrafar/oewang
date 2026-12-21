import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/transactions/transactions_form_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/data/repositories/categories_repository.dart';
import 'package:oewang/data/repositories/transactions_repository.dart';
import 'package:oewang/data/repositories/vault_repository.dart';
import 'package:oewang/data/repositories/wallets_repository.dart';
import 'package:oewang/data/repositories/workspaces_repository.dart';
import 'package:oewang/data/repositories_fake/categories_repository_fake.dart';
import 'package:oewang/data/repositories_fake/transactions_repository_fake.dart';
import 'package:oewang/data/repositories_fake/vault_repository_fake.dart';
import 'package:oewang/data/repositories_fake/wallets_repository_fake.dart';
import 'package:oewang/data/repositories_fake/workspaces_repository_fake.dart';
import 'package:oewang/domain/models/receipt_draft.dart';
import 'package:oewang/domain/models/session.dart';

import '../support/transaction_settings_fake.dart';

class _FixedSession extends SessionController {
  @override
  AsyncValue<Session?> build() =>
      const AsyncData(Session(userId: 'u', workspaceId: 'ws', role: 'owner'));
}

Widget _form(TransactionFormScreen screen) => ProviderScope(
  overrides: [
    transactionSettingsOverride(),
    workspacesRepositoryProvider.overrideWith(
      (ref) => WorkspacesRepositoryFake() as WorkspacesRepository,
    ),
    sessionControllerProvider.overrideWith(_FixedSession.new),
    walletsRepositoryProvider.overrideWith(
      (ref) => WalletsRepositoryFake() as WalletsRepository,
    ),
    categoriesRepositoryProvider.overrideWith(
      (ref) => CategoriesRepositoryFake() as CategoriesRepository,
    ),
    transactionsRepositoryProvider.overrideWith(
      (ref) => TransactionsRepositoryFake() as TransactionsRepository,
    ),
    vaultRepositoryProvider.overrideWith(
      (ref) => VaultRepositoryFake() as VaultRepository,
    ),
  ],
  child: MaterialApp(theme: AppTheme.light(), home: screen),
);

void main() {
  testWidgets('Continue clears the note and description fields too', (
    tester,
  ) async {
    // Tall enough that the opened keypad leaves the Note row built.
    tester.view
      ..physicalSize = const Size(800, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_form(const TransactionFormScreen()));
    await tester.pumpAndSettle();

    final noteField = find.descendant(
      of: find.byType(Autocomplete<String>),
      matching: find.byType(EditableText),
    );
    await tester.enterText(noteField, 'Lunch');
    final vm =
        ProviderScope.containerOf(
            tester.element(find.byType(Scaffold).first),
          ).read(transactionFormVmProvider((editing: null, receipt: null)))
          ..setDescription('with Ana')
          ..setWallet('w-cash')
          ..setCategory('cat-food')
          ..setAmount(Decimal.fromInt(5000));
    await tester.pumpAndSettle();
    expect(find.text('with Ana'), findsOneWidget);

    // What Continue does once the save succeeds.
    await vm.submit();
    vm.resetForContinue();
    await tester.pumpAndSettle();

    expect(tester.widget<EditableText>(noteField).controller.text, isEmpty);
    expect(find.text('Lunch'), findsNothing);
    expect(find.text('with Ana'), findsNothing);
  });

  testWidgets('Continue clears the receipt tiles with their ids', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(800, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const receipt = ReceiptDraft(vaultFileId: 'vf-1');
    await tester.pumpWidget(
      _form(const TransactionFormScreen(receipt: receipt)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);

    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(transactionFormVmProvider((editing: null, receipt: receipt)))
        .resetForContinue();
    await tester.pumpAndSettle();

    expect(find.byType(GridView), findsNothing);
  });
}
