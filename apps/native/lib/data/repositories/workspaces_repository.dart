import 'package:decimal/decimal.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/domain/models/workspace.dart';
import 'package:oewang/domain/models/workspace_membership.dart';

abstract class WorkspacesRepository {
  /// `GET /v1/workspaces`: every workspace the user belongs to, with the
  /// role in each. Works from a session with no workspace (D109).
  Future<Result<List<WorkspaceMembership>, AppError>> list();

  /// `POST /v1/workspaces` (WS-6). The caller then switches into it.
  Future<Result<Workspace, AppError>> create({
    required String name,
    required String currencyCode,
  });

  /// `GET /v1/workspaces/current`, with `currency_locked` (WAL-6).
  Future<Result<Workspace, AppError>> current();

  /// `PATCH /v1/workspaces/current` with a new currency, while unlocked.
  Future<Result<void, AppError>> setCurrency(String currencyCode);

  /// `GET /v1/workspaces/current/currency/preview?to=` (owner, WAL-7).
  Future<Result<CurrencyPreview, AppError>> previewConversion(String to);

  /// `POST /v1/workspaces/current/currency/convert` (owner, WAL-7, D105).
  Future<Result<void, AppError>> convertCurrency({
    required String currencyCode,
    required Decimal rate,
  });

  /// `GET /v1/workspaces/current/members`.
  Future<Result<List<WorkspaceMember>, AppError>> members();

  /// `POST /v1/workspaces/current/invites` with `{email, role}` (WS-3).
  Future<Result<void, AppError>> invite(String email, String role);

  /// `PATCH /v1/workspaces/current/members/{user_id}` with `{role}`.
  Future<Result<void, AppError>> setMemberRole(String userId, String role);

  /// `DELETE /v1/workspaces/current/members/{user_id}`.
  Future<Result<void, AppError>> removeMember(String userId);

  /// The plan's feature keys, `plan.features` of
  /// `GET /v1/workspaces/current/usage` (D128, PLN-7).
  Future<Result<Set<String>, AppError>> planFeatures();
}
