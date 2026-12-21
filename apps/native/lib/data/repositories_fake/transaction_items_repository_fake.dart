import 'package:decimal/decimal.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/transaction_items_repository.dart';
import 'package:oewang/domain/models/transaction_item.dart';

/// In-memory, deterministic. For widget and unit tests only.
class TransactionItemsRepositoryFake implements TransactionItemsRepository {
  TransactionItemsRepositoryFake({Map<String, List<TransactionItem>>? seed})
    : _items = {
        for (final e in (seed ?? const {}).entries) e.key: [...e.value],
      };

  final Map<String, List<TransactionItem>> _items;

  /// Set to make the next calls fail with it.
  AppError? failWith;

  List<TransactionItem> itemsOf(String transactionId) =>
      List.unmodifiable(_items[transactionId] ?? const []);

  @override
  Future<Result<List<TransactionItem>, AppError>> list(
    String transactionId,
  ) async {
    if (failWith case final e?) return Failure(e);
    return Success(itemsOf(transactionId));
  }

  @override
  Future<Result<TransactionItem, AppError>> create(
    String transactionId, {
    required String name,
    required Decimal amount,
  }) async {
    if (failWith case final e?) return Failure(e);
    final list = _items[transactionId] ??= [];
    final item = TransactionItem(
      id: 'item${list.length + 1}',
      name: name,
      amount: amount,
    );
    list.add(item);
    return Success(item);
  }

  @override
  Future<Result<TransactionItem, AppError>> setCategory(
    String transactionId,
    TransactionItem item,
    String? categoryId,
  ) async {
    if (failWith case final e?) return Failure(e);
    final list = _items[transactionId] ?? [];
    final i = list.indexWhere((x) => x.id == item.id);
    if (i < 0) return const Failure(UnknownError('Item not found'));
    final next = TransactionItem(
      id: item.id,
      name: item.name,
      amount: item.amount,
      categoryId: categoryId,
    );
    list[i] = next;
    return Success(next);
  }
}
