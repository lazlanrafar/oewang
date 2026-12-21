import 'package:flutter/foundation.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/workspaces_repository.dart';
import 'package:oewang/domain/models/workspace.dart';

/// The workspace's members and the three changes an owner or admin makes
/// to them. Who may do what is the API's rule (WS-3, WS-4): a refusal such
/// as `LAST_OWNER` comes back as the error to show, and each change is
/// audited there.
class MembersViewModel extends ChangeNotifier {
  MembersViewModel(this._repo) {
    load();
  }

  final WorkspacesRepository _repo;

  List<WorkspaceMember> members = const [];
  bool loading = true;
  AppError? error;
  bool busy = false;
  bool _disposed = false;

  Future<void> load() async {
    final res = await _repo.members();
    switch (res) {
      case Success(:final value):
        members = value;
        error = null;
      case Failure(error: final e):
        error = e;
    }
    loading = false;
    _notify();
  }

  Future<AppError?> invite(String email, String role) =>
      _run(() => _repo.invite(email.trim(), role));

  Future<AppError?> setRole(String userId, String role) =>
      _run(() => _repo.setMemberRole(userId, role));

  Future<AppError?> remove(String userId) =>
      _run(() => _repo.removeMember(userId));

  /// Runs one change, then lists the members again as the API has them.
  Future<AppError?> _run(Future<Result<void, AppError>> Function() send) async {
    if (busy) return null;
    busy = true;
    _notify();
    final res = await send();
    busy = false;
    if (res case Failure(:final error)) {
      _notify();
      return error;
    }
    await load();
    return null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
