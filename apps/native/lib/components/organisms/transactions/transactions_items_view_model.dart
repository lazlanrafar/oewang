import 'package:flutter/foundation.dart' hide Category;
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/categories_repository.dart';
import 'package:oewang/data/repositories/transaction_items_repository.dart';
import 'package:oewang/domain/models/category.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/transaction_item.dart';

/// A transaction's line items and the categories an item can move to
/// (MOB-11). Writes only the item's category; every total stays the API's
/// (D27).
class TransactionItemsViewModel extends ChangeNotifier {
  TransactionItemsViewModel({
    required TransactionItemsRepository items,
    required CategoriesRepository categories,
    required this.transactionId,
    required TransactionType type,
  }) : _items = items,
       _categoriesRepo = categories,
       _type = switch (type) {
         TransactionType.income => CategoryType.income,
         TransactionType.expense => CategoryType.expense,
         _ => null,
       } {
    load();
  }

  final TransactionItemsRepository _items;
  final CategoriesRepository _categoriesRepo;
  final String transactionId;
  final CategoryType? _type;

  List<TransactionItem> items = const [];
  List<Category> categories = const [];
  bool loading = true;
  AppError? error;

  /// The item whose category is being saved.
  String? savingId;

  bool _disposed = false;

  Future<void> load() async {
    final res = await _items.list(transactionId);
    final cats = await _categoriesRepo.list(type: _type);
    switch (res) {
      case Success(:final value):
        items = value;
        error = null;
      case Failure(error: final e):
        error = e;
    }
    if (cats case Success(:final value)) categories = value;
    loading = false;
    _notify();
  }

  String? categoryName(String? id) {
    for (final c in categories) {
      if (c.id == id) return c.name;
    }
    return null;
  }

  /// Answers the refusal, or null once the item holds [category] (sent, or
  /// queued offline).
  Future<AppError?> setCategory(TransactionItem item, Category category) async {
    if (savingId != null || item.categoryId == category.id) return null;
    savingId = item.id;
    _notify();
    final res = await _items.setCategory(transactionId, item, category.id);
    savingId = null;
    AppError? refused;
    switch (res) {
      case Success(:final value):
        items = [for (final i in items) i.id == value.id ? value : i];
      case Failure(error: final e):
        refused = e;
    }
    _notify();
    return refused;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
