import 'package:cuid2/cuid2.dart';
import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/transaction_items_repository.dart';
import 'package:oewang/data/repositories_remote/dio_error_mapper.dart';
import 'package:oewang/data/services/api/api_client.dart';
import 'package:oewang/data/services/db/app_database.dart';
import 'package:oewang/data/services/sync/sync_service.dart';
import 'package:oewang/domain/models/transaction_item.dart';

/// Line items cached per transaction and written through the queue (MOB-6,
/// MOB-11). The kind is the request path, as for debt payments.
class TransactionItemsRepositoryOffline implements TransactionItemsRepository {
  TransactionItemsRepositoryOffline({
    required ApiClient api,
    required SyncService sync,
  }) : _api = api,
       _sync = sync;

  final ApiClient _api;
  final SyncService _sync;

  Future<List<Json>> _fetch(String transactionId) async {
    final data = envelopeData(
      await _api.get('/transactions/$transactionId/items'),
    );
    return [for (final r in (data as List?) ?? const []) r as Json];
  }

  @override
  Future<Result<List<TransactionItem>, AppError>> list(
    String transactionId,
  ) async {
    final ws = _sync.workspaceId;
    if (ws == null) {
      try {
        return Success([
          for (final r in await _fetch(transactionId))
            TransactionItem.fromJson(r),
        ]);
      } on DioException catch (e) {
        return Failure(mapDioError(e));
      }
    }
    final kind = itemKind(transactionId);
    final error = await _sync.pull(kind, () => _fetch(transactionId));
    if (error != null) return Failure(error);
    return Success([
      for (final r in await _sync.db.rows(ws, kind))
        TransactionItem.fromJson(r),
    ]);
  }

  @override
  Future<Result<TransactionItem, AppError>> create(
    String transactionId, {
    required String name,
    required Decimal amount,
  }) {
    final id = cuid();
    final body = {'id': id, 'name': name, 'amount': amount.toString()};
    return _sync
        .write(
          kind: itemKind(transactionId),
          op: QueueOp.create,
          entityId: id,
          payload: body,
          optimistic: body,
        )
        .mapRow((r) => TransactionItem.fromJson(r!));
  }

  @override
  Future<Result<TransactionItem, AppError>> setCategory(
    String transactionId,
    TransactionItem item,
    String? categoryId,
  ) async {
    final ws = _sync.workspaceId;
    if (ws == null) return const Failure(UnknownError('No workspace'));
    final kind = itemKind(transactionId);
    final row = await _sync.db.row(ws, kind, item.id);
    if (row == null) return const Failure(UnknownError('Item not loaded'));
    // PUT replaces the item, so the body carries every field as cached.
    final body = {
      for (final key in const [
        'name',
        'brand',
        'quantity',
        'unit',
        'unit_price',
        'amount',
        'notes',
      ])
        key: row[key],
      'category_id': categoryId,
    };
    return _sync
        .write(
          kind: kind,
          op: QueueOp.update,
          entityId: item.id,
          payload: body,
          optimistic: {...row, 'category_id': categoryId},
        )
        .mapRow((r) => TransactionItem.fromJson(r!));
  }
}
