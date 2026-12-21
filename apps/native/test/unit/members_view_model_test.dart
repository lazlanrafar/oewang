import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/settings/members/settings_members_view_model.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories_fake/workspaces_repository_fake.dart';
import 'package:oewang/domain/models/workspace.dart';

/// The API's `LAST_OWNER` (WS-4).
class _LastOwner extends WorkspacesRepositoryFake {
  @override
  Future<Result<void, AppError>> removeMember(String userId) async =>
      const Failure(
        ServerError(
          statusCode: 409,
          code: 'LAST_OWNER',
          message: 'A workspace needs an owner.',
        ),
      );
}

Future<MembersViewModel> _open(WorkspacesRepositoryFake repo) async {
  final vm = MembersViewModel(repo);
  while (vm.loading) {
    await Future<void>.delayed(Duration.zero);
  }
  return vm;
}

void main() {
  const ana = WorkspaceMember(
    userId: 'u-2',
    email: 'ana@x.com',
    role: 'member',
  );

  test('OEW-151 invite, change a role and remove, then list again', () async {
    final repo = WorkspacesRepositoryFake(members: const [ana]);
    final vm = await _open(repo);

    expect(await vm.invite(' bo@x.com ', 'admin'), isNull);
    expect(repo.invited, [('bo@x.com', 'admin')]);

    expect(await vm.setRole('u-2', 'admin'), isNull);
    expect(vm.members.single.role, 'admin');

    expect(await vm.remove('u-2'), isNull);
    expect(vm.members, isEmpty);
  });

  test('OEW-151 a refusal is answered and the list stays', () async {
    final vm = await _open(_LastOwner());
    final error = await vm.remove('u-1');
    expect(error?.code, 'LAST_OWNER');
    expect(vm.members, hasLength(1));
    expect(vm.busy, isFalse);
  });
}
