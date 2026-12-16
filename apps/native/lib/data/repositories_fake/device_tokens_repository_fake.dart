import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/device_tokens_repository.dart';
import 'package:oewang/domain/models/push_kind.dart';

class DeviceTokensRepositoryFake implements DeviceTokensRepository {
  DeviceTokensRepositoryFake([List<String>? log]) : log = log ?? [];

  /// `register <token> <platform>` and `unregister <token>`, in call order.
  final List<String> log;

  /// What the last [register] muted.
  Set<PushKind> muted = const {};

  /// Set to make [register] fail.
  AppError? error;

  @override
  Future<Result<void, AppError>> register({
    required String token,
    required String platform,
    required Set<PushKind> muted,
  }) async {
    if (error case final error?) return Failure(error);
    log.add('register $token $platform');
    this.muted = muted;
    return const Success(null);
  }

  @override
  Future<Result<void, AppError>> unregister(String token) async {
    log.add('unregister $token');
    return const Success(null);
  }
}
