import 'package:flutter/foundation.dart' hide Category;
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/categories_repository.dart';
import 'package:oewang/data/repositories/transaction_items_repository.dart';
import 'package:oewang/data/repositories/transactions_repository.dart';
import 'package:oewang/data/repositories/wallets_repository.dart';
import 'package:oewang/domain/models/category.dart';
import 'package:oewang/domain/models/new_transaction_draft.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/transaction_item.dart';
import 'package:oewang/domain/models/wallet.dart';

/// The controls on a chat's saved transaction cards (OEW-135): a row's
/// category, its wallet, its delete, and an item's category. Each goes
/// through the same repository call the app's own screens use, so balances,
/// the audit row and the soft delete stay the API's. What the card shows
/// afterwards is the conversation read again: the API re-reads each card.
class ChatTransactionViewModel extends ChangeNotifier {
  ChatTransactionViewModel({
    required TransactionsRepository transactions,
    required TransactionItemsRepository items,
    required WalletsRepository wallets,
    required CategoriesRepository categories,
  }) : _transactions = transactions,
       _items = items,
       _wallets = wallets,
       _categories = categories {
    _loadPickers();
  }

  final TransactionsRepository _transactions;
  final TransactionItemsRepository _items;
  final WalletsRepository _wallets;
  final CategoriesRepository _categories;

  List<Wallet> wallets = const [];
  List<Category> categories = const [];

  /// The row or item a change is in flight for.
  String? pending;
  bool _disposed = false;

  Future<void> _loadPickers() async {
    if (await _wallets.list() case Success(:final value)) wallets = value;
    if (await _categories.list() case Success(:final value)) categories = value;
    _notify();
  }

  List<Category> categoriesFor(String type) => [
    for (final c in categories)
      if (c.type.name == type) c,
  ];

  Future<AppError?> setCategory(String transactionId, String categoryId) =>
      _run(
        transactionId,
        () => _transactions.setCategory(transactionId, categoryId),
      );

  /// The row is read and saved back with one field changed, as the edit
  /// form does: moving money between wallets is `PATCH`'s job (TXN-4).
  Future<AppError?> setWallet(String transactionId, String walletId) =>
      _run<Transaction>(transactionId, () async {
        final read = await _transactions.get(transactionId);
        switch (read) {
          case Failure(:final error):
            return Failure<Transaction, AppError>(error);
          case Success(value: final t):
            return _transactions.update(t.id, _draft(t, walletId));
        }
      });

  Future<AppError?> delete(String transactionId) =>
      _run(transactionId, () => _transactions.delete(transactionId));

  /// The item is replaced whole (TXN-27): listing first caches it as the
  /// API has it, so every other field goes back unchanged.
  Future<AppError?> setItemCategory(
    String transactionId,
    String itemId,
    String categoryId,
  ) => _run<TransactionItem>(itemId, () async {
    final listed = await _items.list(transactionId);
    switch (listed) {
      case Failure(:final error):
        return Failure<TransactionItem, AppError>(error);
      case Success(:final value):
        final item = value.where((i) => i.id == itemId).firstOrNull;
        if (item == null) {
          return const Failure<TransactionItem, AppError>(
            UnknownError('Item not found'),
          );
        }
        return _items.setCategory(transactionId, item, categoryId);
    }
  });

  Future<AppError?> _run<T>(
    String key,
    Future<Result<T, AppError>> Function() send,
  ) async {
    if (pending != null) return null;
    pending = key;
    _notify();
    final res = await send();
    pending = null;
    _notify();
    return switch (res) {
      Success() => null,
      Failure(:final error) => error,
    };
  }

  static NewTransactionDraft _draft(Transaction t, String walletId) =>
      NewTransactionDraft(
        type: switch (t.type) {
          TransactionType.transferIn ||
          TransactionType.transferOut => TransactionType.transfer,
          final other => other,
        },
        amount: t.amount.amount,
        date: t.date,
        walletId: walletId,
        toWalletId: t.toWalletId,
        toAmount: t.toAmount,
        categoryId: t.categoryId,
        note: t.name,
        description: t.description,
      );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
