import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/transactions/transactions_items_view_model.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/data/repositories_fake/categories_repository_fake.dart';
import 'package:oewang/data/repositories_fake/transaction_items_repository_fake.dart';
import 'package:oewang/domain/models/category.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/transaction_item.dart';

void main() {
  final rice = TransactionItem(
    id: 'i1',
    name: 'Rice',
    amount: Decimal.fromInt(3000),
    categoryId: 'cat-food',
  );
  const rent = Category(
    id: 'cat-rent',
    name: 'Rent',
    type: CategoryType.expense,
  );

  Future<(TransactionItemsViewModel, TransactionItemsRepositoryFake)>
  open() async {
    final repo = TransactionItemsRepositoryFake(
      seed: {
        't1': [rice],
      },
    );
    final vm = TransactionItemsViewModel(
      items: repo,
      categories: CategoriesRepositoryFake(),
      transactionId: 't1',
      type: TransactionType.expense,
    );
    while (vm.loading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return (vm, repo);
  }

  test('MOB-11 loads the items and only the expense categories', () async {
    final (vm, _) = await open();
    expect(vm.loading, isFalse);
    expect(vm.items, [rice]);
    expect(vm.categoryName('cat-food'), 'Food');
    expect(vm.categories.every((c) => c.type == CategoryType.expense), isTrue);
  });

  test('MOB-11 moves an item to another category', () async {
    final (vm, repo) = await open();
    expect(await vm.setCategory(rice, rent), isNull);
    expect(vm.items.single.categoryId, 'cat-rent');
    expect(repo.itemsOf('t1').single.categoryId, 'cat-rent');
  });

  test('MOB-11 clears an item back to no category', () async {
    final (vm, repo) = await open();
    expect(await vm.setCategory(rice, null), isNull);
    expect(repo.itemsOf('t1').single.categoryId, isNull);
  });

  test('MOB-6 adds an item for an exact decimal amount', () async {
    final (vm, repo) = await open();
    expect(await vm.add(' Tea ', '12.50'), isNull);
    expect(vm.items.last.name, 'Tea');
    expect(repo.itemsOf('t1').last.amount, Decimal.parse('12.5'));
  });

  test('MOB-6 refuses an amount it would have to guess at', () async {
    final (vm, repo) = await open();
    for (final amount in ['15,000', '0', '-1', 'abc']) {
      expect(
        await vm.add('Tea', amount),
        isA<ValidationError>(),
        reason: amount,
      );
    }
    expect(repo.itemsOf('t1'), [rice]);
  });

  test(
    'MOB-11 a refusal is answered and the item keeps its category',
    () async {
      final (vm, repo) = await open();
      repo.failWith = const UnknownError('No');
      expect(await vm.setCategory(rice, rent), isA<AppError>());
      expect(vm.items.single.categoryId, 'cat-food');
      expect(vm.savingId, isNull);
    },
  );
}
