import 'package:decimal/decimal.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

/// One line item of a transaction (`ItemView`). Items move no money; only the
/// transaction's own amount does (TXN-12). [amount] is in the transaction's
/// currency.
@immutable
class TransactionItem extends Equatable {
  const TransactionItem({
    required this.id,
    required this.name,
    required this.amount,
    this.categoryId,
  });

  factory TransactionItem.fromJson(Map<String, dynamic> json) =>
      TransactionItem(
        id: json['id'] as String,
        name: json['name'] as String,
        amount: Decimal.parse(json['amount'] as String),
        categoryId: json['category_id'] as String?,
      );

  final String id;
  final String name;
  final Decimal amount;
  final String? categoryId;

  @override
  List<Object?> get props => [id, name, amount, categoryId];
}
