import 'package:decimal/decimal.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/domain/models/transaction_item.dart';

/// A transaction's line items (`/v1/transactions/{id}/items`, MOB-11).
abstract class TransactionItemsRepository {
  Future<Result<List<TransactionItem>, AppError>> list(String transactionId);

  /// Adds an item without a category, so it reads as the transaction's. The
  /// create carries a client id, so it queues offline and a replay adds it
  /// once (MOB-6, D114).
  Future<Result<TransactionItem, AppError>> create(
    String transactionId, {
    required String name,
    required Decimal amount,
  });

  /// Moves one item to [categoryId] (null clears it). Queued offline like the
  /// other writes (MOB-6).
  Future<Result<TransactionItem, AppError>> setCategory(
    String transactionId,
    TransactionItem item,
    String? categoryId,
  );
}
