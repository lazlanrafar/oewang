import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/dto/transaction_dto.dart';
import 'package:oewang/data/repositories/transactions_repository.dart';
import 'package:oewang/data/repositories_remote/dio_error_mapper.dart';
import 'package:oewang/data/services/api/api_client.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/new_transaction_draft.dart';
import 'package:oewang/domain/models/transaction.dart';

class TransactionsRepositoryRemote implements TransactionsRepository {
  TransactionsRepositoryRemote(this._api);

  final ApiClient _api;

  @override
  Future<Result<List<Transaction>, AppError>> list(
    TransactionsListQuery query,
  ) async {
    try {
      final data = envelopeData(
        await _api.get(
          '/transactions',
          queryParameters: {
            'start_date': TransactionDto.dayFormat.format(query.from),
            'end_date': TransactionDto.dayFormat.format(query.to),
            'limit': query.limit,
            'page': query.page,
            'type': query.type?.wire,
          },
        ),
      );
      return Success([
        for (final row in (data as List?) ?? const [])
          TransactionDto.fromJson(row as Map<String, dynamic>).toDomain(),
      ]);
    } on DioException catch (e) {
      return Failure(mapDioError(e));
    }
  }

  @override
  Future<Result<TransactionsSummary, AppError>> summary({
    required DateTime from,
    required DateTime to,
  }) async {
    try {
      final data =
          envelopeData(
                await _api.get(
                  '/transactions/summary',
                  queryParameters: {
                    'start_date': TransactionDto.dayFormat.format(from),
                    'end_date': TransactionDto.dayFormat.format(to),
                  },
                ),
              )!
              as Map<String, dynamic>;
      final currency = data['currency_code'] as String;
      Money total(String type) {
        for (final row in data['by_type'] as List) {
          final m = row as Map<String, dynamic>;
          if (m['type'] == type) {
            return Money.parse(m['total'] as String, currency: currency);
          }
        }
        return Money(amount: Decimal.zero, currency: currency);
      }

      return Success(
        TransactionsSummary(
          currency: currency,
          income: total('income'),
          expense: total('expense'),
        ),
      );
    } on DioException catch (e) {
      return Failure(mapDioError(e));
    }
  }

  @override
  Future<Result<Transaction, AppError>> get(String id) =>
      _write(() => _api.get('/transactions/$id'));

  // Writes go through TransactionsRepositoryOffline and SyncService, which
  // send the client id and If-Match (D114, D115).
  @override
  Future<Result<Transaction, AppError>> create(NewTransactionDraft draft) =>
      throw UnsupportedError('Use TransactionsRepositoryOffline.create');

  @override
  Future<Result<Transaction, AppError>> update(
    String id,
    NewTransactionDraft draft,
  ) => throw UnsupportedError('Use TransactionsRepositoryOffline.update');

  @override
  Future<Result<void, AppError>> delete(String id) =>
      throw UnsupportedError('Use TransactionsRepositoryOffline.delete');

  @override
  Future<Result<void, AppError>> setCategory(
    String id,
    String? categoryId,
  ) async {
    try {
      await _api.post(
        '/transactions/bulk-update',
        data: {
          'ids': [id],
          'category_id': categoryId,
        },
      );
      return const Success(null);
    } on DioException catch (e) {
      return Failure(mapDioError(e));
    }
  }

  /// One row out of the envelope.
  Future<Result<Transaction, AppError>> _write(
    Future<Response<dynamic>> Function() send,
  ) async {
    try {
      final data = envelopeData(await send());
      return Success(
        TransactionDto.fromJson(data! as Map<String, dynamic>).toDomain(),
      );
    } on DioException catch (e) {
      return Failure(mapDioError(e));
    }
  }
}
