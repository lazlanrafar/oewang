import 'package:flutter/foundation.dart';

/// A receipt queued for the background reader (`QueuedView`, AI-12, D131):
/// `pending` and `processing` are still running, `done` saved
/// [transactionId], `failed` ended with [code].
@immutable
class ReceiptJob {
  const ReceiptJob({
    required this.vaultFileId,
    this.id,
    this.status = 'pending',
    this.code,
    this.transactionId,
  });

  factory ReceiptJob.fromJson(Map<String, dynamic> json) => ReceiptJob(
    id: json['id'] as String?,
    vaultFileId: json['vault_file_id'] as String,
    status: json['status'] as String? ?? 'pending',
    code: json['code'] as String?,
    transactionId: json['transaction_id'] as String?,
  );

  /// Null until the API has answered for it.
  final String? id;
  final String vaultFileId;
  final String status;

  /// A pending job with a code is waiting for a busy reader (D95).
  final String? code;
  final String? transactionId;

  bool get isActive => status == 'pending' || status == 'processing';
}
