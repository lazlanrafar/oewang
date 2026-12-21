import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/domain/models/transaction_item.dart';

/// A transaction's line items (`/v1/transactions/{id}/items`, MOB-11).
abstract class TransactionItemsRepository {
  Future<Result<List<TransactionItem>, AppError>> list(String transactionId);

  /// Moves one item to [categoryId] (null clears it). Queued offline like the
  /// other writes (MOB-6).
  Future<Result<TransactionItem, AppError>> setCategory(
    String transactionId,
    TransactionItem item,
    String? categoryId,
  );
}
