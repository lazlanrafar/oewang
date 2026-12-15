import 'dart:io';
import 'dart:typed_data';

import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/domain/models/account_deletion.dart';
import 'package:oewang/domain/models/user_profile.dart';

abstract class UsersRepository {
  Future<Result<UserProfile, AppError>> getProfile();

  /// Updates the editable fields of the user profile. Returns the new profile.
  Future<Result<UserProfile, AppError>> updateProfile({
    String? name,
    String? mobile,
  });

  /// `PUT /v1/auth/me/avatar`: a JPEG, PNG or WebP up to 700 KB, stored as a
  /// 256px square. Returns the new photo version id (`profile_picture`).
  Future<Result<String, AppError>> uploadAvatar(File file);

  /// `GET /v1/auth/me/avatar`: the photo's bytes, or null when there is none
  /// (AUTH-13).
  Future<Result<Uint8List?, AppError>> avatar();

  /// `PUT /v1/auth/me/colors`: both colours every time, `#rrggbb` or null for
  /// the default (UI-9, D100).
  Future<Result<void, AppError>> updateColors({
    required String? incomeColor,
    required String? expenseColor,
  });

  /// `GET /v1/auth/me/deletion`: the workspaces the user owns that others
  /// still use. Each needs a [WorkspaceDecision] before [deleteAccount].
  Future<Result<List<SharedWorkspace>, AppError>> deletionPreview();

  /// `POST /v1/auth/me/delete`: anonymises the user at once, deletes the
  /// workspaces they own alone, and applies [decisions] to the shared ones.
  /// Every token of the user dies, so the caller forgets the session
  /// locally (`SessionController.accountDeleted`), without calling the API.
  Future<Result<void, AppError>> deleteAccount(
    List<WorkspaceDecision> decisions,
  );
}
