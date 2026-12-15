import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:oewang/core/command/command.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/users_repository.dart';
import 'package:oewang/domain/models/account_deletion.dart';

/// Settings → Delete Account. Loads the owned workspaces others still use,
/// holds a decision for each and the typed confirmation, and sends both.
class DeleteAccountViewModel extends ChangeNotifier {
  DeleteAccountViewModel(this._users) {
    delete = Command<void, void>(_runDelete)..addListener(notifyListeners);
    unawaited(load());
  }

  static const confirmWord = 'DELETE';

  final UsersRepository _users;
  late final Command<void, void> delete;

  bool loading = true;
  AppError? loadError;
  List<SharedWorkspace> workspaces = const [];
  final Map<String, WorkspaceDecision> decisions = {};
  String confirmText = '';
  bool _disposed = false;

  /// Why the last delete failed, in words; null when it did not.
  String? get deleteError => switch (delete.error) {
    null => null,
    AppError(code: 'WORKSPACE_DECISION_REQUIRED') =>
      'Your workspaces changed. Choose again for each one below.',
    AppError(code: 'INVALID_TRANSFER_TARGET') =>
      'That person is no longer a member. Choose someone else, or delete '
          'the workspace.',
    AppError(code: 'NOT_FOUND') =>
      'A workspace was already removed. The list below is up to date.',
    AppError(code: 'DELETE_CONFIRMATION_REQUIRED') =>
      'Type $confirmWord to confirm.',
    final e => e.message,
  };

  bool get canDelete =>
      !loading &&
      loadError == null &&
      !delete.running &&
      confirmText == confirmWord &&
      workspaces.every((w) => decisions.containsKey(w.id));

  Future<void> load() async {
    loading = true;
    loadError = null;
    notifyListeners();
    final res = await _users.deletionPreview();
    if (_disposed) return;
    switch (res) {
      case Success(:final value):
        workspaces = value;
        // Keep a choice only while it still names this workspace's member.
        decisions.removeWhere((id, d) {
          final w = value.where((w) => w.id == id).firstOrNull;
          return w == null ||
              (d.toUserId != null &&
                  !w.members.any((m) => m.userId == d.toUserId));
        });
      case Failure(:final error):
        loadError = error;
    }
    loading = false;
    notifyListeners();
  }

  void decide(WorkspaceDecision decision) {
    decisions[decision.workspaceId] = decision;
    notifyListeners();
  }

  void setConfirmText(String value) {
    confirmText = value;
    notifyListeners();
  }

  /// True when the account is gone.
  Future<bool> submit() async {
    if (!canDelete) return false;
    await delete.run(null);
    final code = delete.error?.code;
    if (const {
      'WORKSPACE_DECISION_REQUIRED',
      'INVALID_TRANSFER_TARGET',
      'NOT_FOUND',
    }.contains(code)) {
      await load();
    }
    return delete.error == null;
  }

  Future<Result<void, AppError>> _runDelete(void _) =>
      _users.deleteAccount([for (final w in workspaces) decisions[w.id]!]);

  @override
  void dispose() {
    _disposed = true;
    delete
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}
