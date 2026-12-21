import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/chat/chat_transaction_view_model.dart';
import 'package:oewang/data/repositories_fake/categories_repository_fake.dart';
import 'package:oewang/data/repositories_fake/transaction_items_repository_fake.dart';
import 'package:oewang/data/repositories_fake/transactions_repository_fake.dart';
import 'package:oewang/data/repositories_fake/wallets_repository_fake.dart';
import 'package:oewang/data/repositories_remote/dio_error_mapper.dart';
import 'package:oewang/domain/models/chat.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/transaction_item.dart';

void main() {
  final saved = Transaction(
    id: 't1',
    type: TransactionType.expense,
    amount: Money(amount: Decimal.fromInt(20000)),
    date: DateTime(2026, 11, 28),
    walletId: 'w-cash',
    categoryId: 'cat-food',
    name: 'Galon',
  );

  (
    ChatTransactionViewModel,
    TransactionsRepositoryFake,
    TransactionItemsRepositoryFake,
  )
  build() {
    final transactions = TransactionsRepositoryFake(seed: [saved]);
    final items = TransactionItemsRepositoryFake(
      seed: {
        't1': [
          TransactionItem(id: 'i1', name: 'Aqua', amount: Decimal.fromInt(1)),
        ],
      },
    );
    return (
      ChatTransactionViewModel(
        transactions: transactions,
        items: items,
        wallets: WalletsRepositoryFake(),
        categories: CategoriesRepositoryFake(),
      ),
      transactions,
      items,
    );
  }

  test('OEW-140 a transaction card is kept, an unknown kind dropped', () {
    expect(
      ChatArtifact.read('transaction', {'transaction_id': 't1'}),
      isNotNull,
    );
    expect(ChatArtifact.read('mystery', {'a': 1}), isNull);
  });

  test(
    'OEW-140 the wallet is saved back with every other field kept',
    () async {
      final (vm, transactions, _) = build();
      expect(await vm.setWallet('t1', 'w-bank'), isNull);
      final t = transactions.items.single;
      expect(t.walletId, 'w-bank');
      expect(t.categoryId, 'cat-food');
      expect(t.amount.amount, Decimal.fromInt(20000));
      expect(t.name, 'Galon');
    },
  );

  test('OEW-140 category, item category and delete', () async {
    final (vm, transactions, items) = build();
    expect(await vm.setCategory('t1', 'cat-rent'), isNull);
    expect(transactions.items.single.categoryId, 'cat-rent');
    expect(await vm.setItemCategory('t1', 'i1', 'cat-rent'), isNull);
    expect(items.itemsOf('t1').single.categoryId, 'cat-rent');
    expect(await vm.delete('t1'), isNull);
    expect(transactions.items, isEmpty);
  });

  test('OEW-140 plan refusals read as plain words', () {
    expect(
      messageForCode('FEATURE_NOT_IN_PLAN', {'feature': 'chat'}),
      contains('does not include the assistant'),
    );
    expect(messageForCode('QUOTA_TOKENS_EXCEEDED'), contains('AI tokens'));
    expect(messageForCode('AI_UNAVAILABLE'), isNull);
  });
}
