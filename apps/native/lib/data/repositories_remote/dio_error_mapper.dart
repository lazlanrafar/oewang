import 'package:dio/dio.dart';
import 'package:oewang/core/logging/app_logger.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/data/services/api/owe1/owe1_protocol.dart';

final _log = createLogger('api');

/// An operator shut this account or workspace out (D127). The API's own
/// message is written for developers; these are what a person reads.
const _shutOut = {
  'USER_DISABLED': 'This account is disabled. Contact Oewang support.',
  'WORKSPACE_SUSPENDED':
      'This workspace is suspended by Oewang. Its data is kept. Switch to '
      'another workspace in More, or contact Oewang support.',
  // The workspace's plan stops here (D128, PLN-7).
  'QUOTA_TOKENS_EXCEEDED':
      'This workspace has used its AI tokens for this month. They renew on '
      'the 1st, or contact Oewang support to change the plan.',
  'QUOTA_STORAGE_EXCEEDED':
      "This workspace's storage is full. Delete files in the vault, or "
      'contact Oewang support to change the plan.',
  // Not a shut-out, but the API's own words ("Enter less than 1,000,...")
  // read oddly on a phone keypad.
  'AMOUNT_TOO_LARGE': 'That amount is too large.',
};

/// What each plan feature is called in a refusal (`details.feature`).
const _featureNames = {
  'chat': 'the assistant',
  'telegram': 'Telegram',
  'receipt_scan': 'receipt scanning',
  'statement_import': 'statement import',
  'mcp': 'MCP',
  'vault': 'file uploads',
};

/// `FEATURE_NOT_IN_PLAN` names the feature when the API says which one.
String? _planMessage(String? code, Object? details) {
  if (code != 'FEATURE_NOT_IN_PLAN') return null;
  return planRefusal(details is Map ? details['feature'] as String? : null);
}

/// What a screen says where the plan leaves [feature] out (D128, PLN-7),
/// the same words as the API's refusal.
String planRefusal(String? feature) =>
    "This workspace's plan does not include "
    '${_featureNames[feature] ?? 'this feature'}. '
    'Contact Oewang support to change the plan.';

/// The plain words for an API error [code] a person can act on, or null
/// when the code has none. For codes that arrive outside a response, such
/// as a chat stream's `error` event.
String? messageForCode(String? code, [Object? details]) =>
    _shutOut[code] ?? _planMessage(code, details);

/// Single conversion from [DioException] to [AppError], reading the API's
/// envelope (docs/api/conventions.md#the-envelope).
AppError mapDioError(DioException e) {
  final status = e.response?.statusCode;
  final body = e.response?.data;
  final error = body is Map ? body['error'] : null;
  final code = error is Map ? error['code'] as String? : null;
  final message =
      _shutOut[code] ??
      _planMessage(code, error is Map ? error['details'] : null) ??
      (error is Map ? error['message'] as String? : null) ??
      'Something went wrong';
  // Never the body: it is a decrypted payload (OPS-3).
  _log.warn('request failed', {
    'method': e.requestOptions.method,
    'path': e.requestOptions.path,
    'status': status,
    'code': code,
    'type': e.type.name,
  });

  if (e.error is Owe1Exception) {
    return ServerError(
      statusCode: status ?? 0,
      code: 'TRANSPORT_UNEXPECTED_RESPONSE',
      message: 'Could not open a secure connection',
    );
  }
  if (e.type == DioExceptionType.connectionError ||
      e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.receiveTimeout ||
      e.type == DioExceptionType.sendTimeout) {
    return const NetworkError();
  }
  if (status == 401) return UnauthorizedError(message, code);
  final fields = error is Map ? error['fields'] : null;
  if (fields is Map && fields.isNotEmpty) {
    final map = fields.map((k, v) => MapEntry('$k', '$v'));
    return ValidationError(
      field: map.keys.first,
      message: map.values.first,
      fields: map,
    );
  }
  if (status != null && status >= 400) {
    return ServerError(statusCode: status, message: message, code: code);
  }
  return UnknownError(message);
}
