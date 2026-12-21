import 'package:decimal/decimal.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:oewang/domain/models/money.dart';

/// Transaction kind as encoded by the API (`income | expense | transfer`).
/// `transfer-in` / `transfer-out` are the old API's and only read.
enum TransactionType {
  income,
  expense,
  transfer,
  transferIn,
  transferOut;

  static TransactionType fromWire(String raw) {
    switch (raw) {
      case 'income':
        return TransactionType.income;
      case 'expense':
        return TransactionType.expense;
      case 'transfer':
        return TransactionType.transfer;
      case 'transfer-in':
        return TransactionType.transferIn;
      case 'transfer-out':
        return TransactionType.transferOut;
      default:
        return TransactionType.expense;
    }
  }

  String get wire => switch (this) {
    TransactionType.income => 'income',
    TransactionType.expense => 'expense',
    TransactionType.transfer => 'transfer',
    TransactionType.transferIn => 'transfer-in',
    TransactionType.transferOut => 'transfer-out',
  };
}

/// Reference shape used inside [Transaction] for related entities.
@immutable
class NamedRef extends Equatable {
  const NamedRef({required this.id, required this.name});
  final String id;
  final String name;
  @override
  List<Object?> get props => [id, name];
}

/// A vault file attached to a transaction (e.g. a receipt photo). `id` is
/// the vault file id — the same value a transaction's `attachmentIds` sends.
@immutable
class TransactionAttachment extends Equatable {
  const TransactionAttachment({required this.id, this.name, this.type});
  final String id;
  final String? name;
  final String? type;
  @override
  List<Object?> get props => [id, name, type];
}

@immutable
class Transaction extends Equatable {
  Transaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.date,
    required this.walletId,
    Decimal? baseAmount,
    this.toWalletId,
    this.toAmount,
    this.categoryId,
    this.name,
    this.description,
    this.wallet,
    this.toWallet,
    this.category,
    this.attachments = const [],
    this.otherCategoryCount = 0,
    this.matchedAmount,
  }) : baseAmount = baseAmount ?? amount.amount;

  final String id;
  final TransactionType type;

  /// In the wallet's own currency, as entered against the wallet.
  final Money amount;

  /// The same movement in the workspace's currency, computed by the API at
  /// write time (D39). Sums across wallets add this, never [amount], which
  /// may be in different currencies.
  final Decimal baseAmount;

  /// Local calendar day of the transaction. Time-of-day is dropped.
  final DateTime date;

  final String walletId;
  final String? toWalletId;

  /// A transfer's figure in the destination wallet's currency.
  final Decimal? toAmount;
  final String? categoryId;

  final String? name;
  final String? description;

  final NamedRef? wallet;
  final NamedRef? toWallet;
  final NamedRef? category;
  final List<TransactionAttachment> attachments;

  /// How many categories other than [category] the line items span (TXN-26).
  /// Counted by the API, never here.
  final int otherCategoryCount;

  /// Under a category filter, the part of [amount] that falls in the filtered
  /// categories (TXN-25). Null with no filter, or when it is the whole amount.
  final Money? matchedAmount;

  bool get isIncome => type == TransactionType.income;
  bool get isExpense => type == TransactionType.expense;

  @override
  List<Object?> get props => [
    id,
    type,
    amount,
    baseAmount,
    date,
    walletId,
    toWalletId,
    toAmount,
    categoryId,
    name,
    description,
    wallet,
    toWallet,
    category,
    attachments,
    otherCategoryCount,
    matchedAmount,
  ];
}

/// Totals for a date range from `GET /v1/transactions/summary`, in the
/// workspace's currency. Computed by the API (D27), never summed here.
@immutable
class TransactionsSummary extends Equatable {
  const TransactionsSummary({
    required this.currency,
    required this.income,
    required this.expense,
    this.byWallet = const [],
    this.byNote = const [],
  });

  /// `GET /v1/transactions/summary`'s body. Every figure is the API's (D27).
  factory TransactionsSummary.fromJson(Map<String, dynamic> json) {
    final currency = json['currency_code'] as String;
    Money total(String type) {
      for (final row in (json['by_type'] as List? ?? const [])) {
        final m = row as Map<String, dynamic>;
        if (m['type'] == type) {
          return Money.parse(m['total'] as String, currency: currency);
        }
      }
      return Money.zero(currency: currency);
    }

    List<Map<String, dynamic>> rows(String key) =>
        (json[key] as List? ?? const []).cast<Map<String, dynamic>>();

    return TransactionsSummary(
      currency: currency,
      income: total('income'),
      expense: total('expense'),
      byWallet: [
        for (final r in rows('by_wallet'))
          WalletTotal(
            walletId: r['wallet_id'] as String,
            walletName: r['wallet_name'] as String? ?? '',
            type: r['type'] as String,
            total: Money.parse(r['total'] as String, currency: currency),
            amount: Money.parse(
              r['amount'] as String,
              currency: r['currency_code'] as String? ?? currency,
            ),
            count: (r['count'] as num?)?.toInt() ?? 0,
          ),
      ],
      byNote: [
        for (final r in rows('by_note'))
          NoteTotal(
            note: r['note'] as String? ?? '',
            type: r['type'] as String,
            total: Money.parse(r['total'] as String, currency: currency),
            count: (r['count'] as num?)?.toInt() ?? 0,
          ),
      ],
    );
  }

  factory TransactionsSummary.zero(String currency) => TransactionsSummary(
    currency: currency,
    income: Money.zero(currency: currency),
    expense: Money.zero(currency: currency),
  );

  final String currency;
  final Money income;
  final Money expense;

  /// Per wallet and type, largest `total` first. A transfer counts under
  /// the wallet it leaves.
  final List<WalletTotal> byWallet;

  /// Per note (the trimmed `name`) and type, by count then total.
  final List<NoteTotal> byNote;

  Money get net => income - expense;

  /// The API's shape again, so the offline cache can keep the last answer.
  Map<String, dynamic> toJson() => {
    'currency_code': currency,
    'by_type': [
      {'type': 'income', 'total': income.amount.toString()},
      {'type': 'expense', 'total': expense.amount.toString()},
    ],
    'by_wallet': [
      for (final w in byWallet)
        {
          'wallet_id': w.walletId,
          'wallet_name': w.walletName,
          'currency_code': w.amount.currency,
          'type': w.type,
          'total': w.total.amount.toString(),
          'amount': w.amount.amount.toString(),
          'count': w.count,
        },
    ],
    'by_note': [
      for (final n in byNote)
        {
          'note': n.note,
          'type': n.type,
          'total': n.total.amount.toString(),
          'count': n.count,
        },
    ],
  };

  @override
  List<Object?> get props => [currency, income, expense, byWallet, byNote];
}

/// One `by_wallet` row: [total] in the workspace currency, [amount] in the
/// wallet's own.
@immutable
class WalletTotal extends Equatable {
  const WalletTotal({
    required this.walletId,
    required this.walletName,
    required this.type,
    required this.total,
    required this.amount,
    required this.count,
  });

  final String walletId;
  final String walletName;
  final String type;
  final Money total;
  final Money amount;
  final int count;

  @override
  List<Object?> get props => [walletId, type, total, amount, count];
}

/// One `by_note` row; transactions with no name share `note: ""`.
@immutable
class NoteTotal extends Equatable {
  const NoteTotal({
    required this.note,
    required this.type,
    required this.total,
    required this.count,
  });

  final String note;
  final String type;
  final Money total;
  final int count;

  @override
  List<Object?> get props => [note, type, total, count];
}
