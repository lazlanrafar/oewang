import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/receipts_repository.dart';
import 'package:oewang/domain/models/receipt_draft.dart';
import 'package:oewang/domain/models/receipt_job.dart';

/// Answers [next] for every parse; records what was queued and seen, and
/// answers [jobs] as the API's current job rows.
class ReceiptsRepositoryFake implements ReceiptsRepository {
  ReceiptsRepositoryFake(this.next);

  Result<ReceiptDraft, AppError> Function(String vaultFileId) next;
  final queued = <String>[];

  /// The current job per vault file id.
  final jobRows = <String, ReceiptJob>{};
  final seen = <String>[];

  @override
  Future<Result<ReceiptDraft, AppError>> parse(String vaultFileId) async =>
      next(vaultFileId);

  @override
  Future<Result<void, AppError>> queue(
    String vaultFileId, {
    String? sessionId,
    bool immediate = false,
  }) async {
    queued.add(vaultFileId);
    return const Success(null);
  }

  @override
  Future<Result<List<ReceiptJob>, AppError>> jobs(
    List<String> vaultFileIds,
  ) async => Success([for (final id in vaultFileIds) ?jobRows[id]]);

  @override
  Future<Result<void, AppError>> markSeen(List<String> jobIds) async {
    seen.addAll(jobIds);
    return const Success(null);
  }
}
