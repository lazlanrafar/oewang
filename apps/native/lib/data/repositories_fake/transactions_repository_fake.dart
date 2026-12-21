import 'package:decimal/decimal.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/transactions_repository.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/new_transaction_draft.dart';
import 'package:oewang/domain/models/transaction.dart';

/// In-memory, deterministic. For widget and unit tests only.
class TransactionsRepositoryFake implements TransactionsRepository {
  TransactionsRepositoryFake({List<Transaction>? seed, this.currency = 'IDR'})
    : _items = [...?seed];

  final String currency;
  final List<Transaction> _items;
  int _nextId = 1;

  List<Transaction> get items => List.unmodifiable(_items);

  /// What [summary] answers for `by_wallet` and `by_note`, set by a test.
  List<WalletTotal> byWallet = const [];
  List<NoteTotal> byNote = const [];

  @override
  Future<Result<List<Transaction>, AppError>> list(
    TransactionsListQuery query,
  ) async {
    final inRange =
        _items
            .where(
              (t) =>
                  !t.date.isBefore(_day(query.from)) &&
                  !t.date.isAfter(_day(query.to)) &&
                  (query.type == null || t.type == query.type),
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return Success(
      inRange.skip((query.page - 1) * query.limit).take(query.limit).toList(),
    );
  }

  @override
  Future<Result<TransactionsSummary, AppError>> summary({
    required DateTime from,
    required DateTime to,
  }) async {
    var income = Decimal.zero;
    var expense = Decimal.zero;
    for (final t in _items) {
      if (t.date.isBefore(_day(from)) || t.date.isAfter(_day(to))) continue;
      if (t.isIncome) income += t.baseAmount;
      if (t.isExpense) expense += t.baseAmount;
    }
    return Success(
      TransactionsSummary(
        currency: currency,
        income: Money(amount: income, currency: currency),
        expense: Money(amount: expense, currency: currency),
        byWallet: byWallet,
        byNote: byNote,
      ),
    );
  }

  @override
  Future<Result<Transaction, AppError>> get(String id) async {
    final i = _items.indexWhere((t) => t.id == id);
    return i == -1 ? const Failure(_notFound) : Success(_items[i]);
  }

  @override
  Future<Result<Transaction, AppError>> create(
    NewTransactionDraft draft,
  ) async {
    final created = _from('fake-${_nextId++}', draft);
    _items.add(created);
    return Success(created);
  }

  @override
  Future<Result<Transaction, AppError>> update(
    String id,
    NewTransactionDraft draft,
  ) async {
    final i = _items.indexWhere((t) => t.id == id);
    if (i == -1) return const Failure(_notFound);
    return Success(_items[i] = _from(id, draft));
  }

  @override
  Future<Result<void, AppError>> delete(String id) async {
    _items.removeWhere((t) => t.id == id);
    return const Success<void, AppError>(null);
  }

  @override
  Future<Result<void, AppError>> setCategory(
    String id,
    String? categoryId,
  ) async {
    final i = _items.indexWhere((t) => t.id == id);
    if (i < 0) return const Failure(UnknownError('Not found'));
    final t = _items[i];
    _items[i] = Transaction(
      id: t.id,
      type: t.type,
      amount: t.amount,
      date: t.date,
      walletId: t.walletId,
      baseAmount: t.baseAmount,
      toWalletId: t.toWalletId,
      toAmount: t.toAmount,
      categoryId: categoryId,
      name: t.name,
      description: t.description,
      wallet: t.wallet,
      toWallet: t.toWallet,
    );
    return const Success(null);
  }

  Transaction _from(String id, NewTransactionDraft d) => Transaction(
    id: id,
    type: d.type,
    amount: Money(amount: d.amount, currency: currency),
    date: _day(d.date),
    walletId: d.walletId,
    toWalletId: d.toWalletId,
    categoryId: d.categoryId,
    name: d.note,
    description: d.description,
  );

  static const _notFound = ServerError(
    statusCode: 404,
    message: 'Transaction not found',
    code: 'TRANSACTION_NOT_FOUND',
  );

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
}
