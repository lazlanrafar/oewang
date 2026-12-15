import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/transactions/transactions_form_view_model.dart';
import 'package:oewang/data/repositories_fake/categories_repository_fake.dart';
import 'package:oewang/data/repositories_fake/transactions_repository_fake.dart';
import 'package:oewang/data/repositories_fake/vault_repository_fake.dart';
import 'package:oewang/data/repositories_fake/wallets_repository_fake.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/domain/models/new_transaction_draft.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/wallet.dart';

class _RecordingTransactions extends TransactionsRepositoryFake {
  NewTransactionDraft? last;

  @override
  Future<Result<Transaction, AppError>> create(NewTransactionDraft draft) {
    last = draft;
    return super.create(draft);
  }
}

void main() {
  group('TransactionFormViewModel', () {
    late TransactionsRepositoryFake txRepo;
    late TransactionFormViewModel vm;

    setUp(() async {
      txRepo = TransactionsRepositoryFake();
      vm = TransactionFormViewModel(
        transactions: txRepo,
        wallets: WalletsRepositoryFake(),
        categories: CategoriesRepositoryFake(),
        vault: VaultRepositoryFake(),
      );
      // Let the pickers settle.
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });

    tearDown(() => vm.dispose());

    test('pickers load wallets + categories from the repos', () {
      expect(vm.walletOptions, isNotEmpty);
      expect(vm.categoryOptions, isNotEmpty);
      // Default type is expense — should only see expense categories.
      expect(
        vm.categoryOptions.every((c) => c.name == 'Food' || c.name == 'Rent'),
        isTrue,
      );
    });

    test('switching type filters categories + clears the selection', () {
      vm.setCategory('cat-food');
      expect(vm.state.categoryId, 'cat-food');
      vm.setType(TransactionType.income);
      expect(vm.state.categoryId, isNull);
      expect(vm.categoryOptions.every((c) => c.name != 'Food'), isTrue);
    });

    test('canSave gates on amount + wallet + category', () {
      expect(vm.canSave, isFalse);
      vm
        ..setWallet('w-cash')
        ..setCategory('cat-food');
      expect(vm.canSave, isFalse); // amount still 0
      vm.setAmount(Decimal.fromInt(15000));
      expect(vm.canSave, isTrue);
    });

    test('transfer requires from + to that differ; swap swaps them', () {
      vm
        ..setType(TransactionType.transfer)
        ..setAmount(Decimal.fromInt(50000));
      expect(vm.canSave, isFalse);
      vm
        ..setWallet('w-cash')
        ..setToWallet('w-cash');
      expect(vm.canSave, isFalse); // same wallet
      vm.setToWallet('w-bca');
      expect(vm.canSave, isTrue);
      vm.swapWallets();
      expect(vm.state.walletId, 'w-bca');
      expect(vm.state.toWalletId, 'w-cash');
    });

    test('switching type or swapping wallets keeps the attachments', () {
      vm
        ..addAttachment('vf-1')
        ..setType(TransactionType.transfer)
        ..setWallet('w-cash')
        ..setToWallet('w-bca')
        ..swapWallets();
      expect(vm.state.attachmentIds, ['vf-1']);
    });

    test('a one-currency transfer sends the amount as to_amount', () async {
      final repo = _RecordingTransactions();
      final transfer = TransactionFormViewModel(
        transactions: repo,
        wallets: WalletsRepositoryFake(),
        categories: CategoriesRepositoryFake(),
        vault: VaultRepositoryFake(),
      );
      addTearDown(transfer.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      transfer
        ..setType(TransactionType.transfer)
        ..setAmount(Decimal.fromInt(50000))
        ..setWallet('w-cash')
        ..setToWallet('w-bca');
      expect(transfer.needsToAmount, isFalse);
      await transfer.submit();
      expect(repo.last?.toAmount, Decimal.fromInt(50000));
    });

    test('a two-currency transfer waits for the received figure', () async {
      final repo = _RecordingTransactions();
      final transfer = TransactionFormViewModel(
        transactions: repo,
        wallets: WalletsRepositoryFake(
          seed: [
            Wallet(id: 'w-idr', name: 'Cash', currency: 'IDR'),
            Wallet(id: 'w-usd', name: 'Card', currency: 'USD'),
          ],
        ),
        categories: CategoriesRepositoryFake(),
        vault: VaultRepositoryFake(),
      );
      addTearDown(transfer.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      transfer
        ..setType(TransactionType.transfer)
        ..setAmount(Decimal.fromInt(160000))
        ..setWallet('w-idr')
        ..setToWallet('w-usd');
      expect(transfer.needsToAmount, isTrue);
      expect(transfer.canSave, isFalse);
      transfer.setToAmount(Decimal.parse('10'));
      expect(transfer.canSave, isTrue);
      await transfer.submit();
      expect(repo.last?.toAmount, Decimal.parse('10'));
    });

    test('switching to transfer clears the prior categoryId', () {
      vm
        ..setCategory('cat-food')
        ..setType(TransactionType.transfer);
      expect(vm.state.categoryId, isNull);
    });

    test('successful save persists via the repo and resets Continue', () async {
      vm
        ..setWallet('w-cash')
        ..setCategory('cat-food')
        ..setAmount(Decimal.fromInt(5000))
        ..setNote('Nasi Jinggo');

      final res = await vm.submit();
      expect(res, isNotNull);
      expect(vm.save.result, isNotNull);
      expect(vm.save.error, isNull);

      vm.resetForContinue();
      expect(vm.state.amount, Decimal.fromInt(0));
      expect(vm.state.note, '');
      // Wallet + category are sticky for the next entry.
      expect(vm.state.walletId, 'w-cash');
      expect(vm.state.categoryId, 'cat-food');
    });
  });
}
