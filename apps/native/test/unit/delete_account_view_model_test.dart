import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/settings/delete_account/settings_delete_account_view_model.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/data/dto/account_deletion_dto.dart';
import 'package:oewang/data/repositories_fake/users_repository_fake.dart';
import 'package:oewang/domain/models/account_deletion.dart';

const _budi = DeletionMember(
  userId: 'u-budi',
  name: 'Budi',
  email: 'budi@example.com',
  role: 'admin',
);

const _family = SharedWorkspace(
  id: 'ws-family',
  name: 'Family',
  members: [_budi],
);
const _shop = SharedWorkspace(id: 'ws-shop', name: 'Shop', members: [_budi]);

Future<DeleteAccountViewModel> _loaded(UsersRepositoryFake users) async {
  final vm = DeleteAccountViewModel(users);
  while (vm.loading) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return vm;
}

void main() {
  test('OEW-155 delete waits for every decision and the exact word', () async {
    final users = UsersRepositoryFake()..shared = const [_family, _shop];
    final vm = await _loaded(users);

    vm.setConfirmText('DELETE');
    expect(vm.canDelete, isFalse, reason: 'no decisions yet');
    vm.decide(const WorkspaceDecision.delete('ws-family'));
    expect(vm.canDelete, isFalse, reason: 'Shop is still open');
    vm.decide(const WorkspaceDecision.transfer('ws-shop', 'u-budi'));
    expect(vm.canDelete, isTrue);
    vm.setConfirmText('delete');
    expect(vm.canDelete, isFalse, reason: 'the word is case-sensitive');
    vm.dispose();
  });

  test('OEW-155 a user owning nothing shared only types the word', () async {
    final vm = await _loaded(UsersRepositoryFake());
    expect(vm.canDelete, isFalse);
    vm.setConfirmText('DELETE');
    expect(vm.canDelete, isTrue);
    vm.dispose();
  });

  test('OEW-155 the decisions go out in the API shape', () async {
    final users = UsersRepositoryFake()..shared = const [_family, _shop];
    final vm = await _loaded(users)
      ..decide(const WorkspaceDecision.delete('ws-family'))
      ..decide(const WorkspaceDecision.transfer('ws-shop', 'u-budi'))
      ..setConfirmText('DELETE');

    expect(await vm.submit(), isTrue);
    expect(
      [for (final d in users.deleteCalls.single) decisionToJson(d)],
      [
        {'id': 'ws-family', 'action': 'delete'},
        {'id': 'ws-shop', 'action': 'transfer', 'to_user_id': 'u-budi'},
      ],
    );
    vm.dispose();
  });

  test('OEW-155 a stale decision reloads the preview and says why', () async {
    final users = UsersRepositoryFake()..shared = const [_family];
    final vm = await _loaded(users)
      ..decide(const WorkspaceDecision.transfer('ws-family', 'u-budi'))
      ..setConfirmText('DELETE');
    // Budi left Family, and Shop gained a member, meanwhile.
    users
      ..shared = const [
        SharedWorkspace(id: 'ws-family', name: 'Family', members: []),
        _shop,
      ]
      ..nextDeleteError = const ServerError(
        statusCode: 422,
        message: 'raw',
        code: 'WORKSPACE_DECISION_REQUIRED',
      );

    expect(await vm.submit(), isFalse);
    expect(vm.deleteError, contains('Choose again'));
    expect(vm.workspaces.map((w) => w.id), ['ws-family', 'ws-shop']);
    expect(vm.decisions, isEmpty, reason: 'Budi is no longer a member');
    expect(vm.canDelete, isFalse);
    vm.dispose();
  });

  test('OEW-155 each refusal reads as words', () async {
    Future<String?> say(String code) async {
      final users = UsersRepositoryFake();
      final vm = await _loaded(users)
        ..setConfirmText('DELETE');
      users.nextDeleteError = ServerError(
        statusCode: 422,
        message: 'as the API said',
        code: code,
      );
      await vm.submit();
      final said = vm.deleteError;
      vm.dispose();
      return said;
    }

    expect(
      await say('INVALID_TRANSFER_TARGET'),
      contains('no longer a member'),
    );
    expect(await say('NOT_FOUND'), contains('already removed'));
    expect(
      await say('DELETE_CONFIRMATION_REQUIRED'),
      'Type DELETE to confirm.',
    );
    expect(await say('SOMETHING_NEW'), 'as the API said');
  });
}
