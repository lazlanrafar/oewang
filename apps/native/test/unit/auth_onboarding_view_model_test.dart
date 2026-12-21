import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/auth/auth_onboarding_view_model.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories_fake/auth_repository_fake.dart';
import 'package:oewang/data/repositories_fake/workspaces_repository_fake.dart';
import 'package:oewang/domain/models/workspace.dart';

/// An owner at the plan's workspace limit (MOB-3).
class _AtLimit extends WorkspacesRepositoryFake {
  @override
  Future<Result<Workspace, AppError>> create({
    required String name,
    required String currencyCode,
  }) async => const Failure(
    ServerError(
      statusCode: 403,
      code: 'WORKSPACE_LIMIT',
      message: 'You can own at most 10 workspaces.',
    ),
  );
}

void main() {
  group('OnboardingViewModel', () {
    Future<OnboardingViewModel> make({WorkspacesRepositoryFake? ws}) async {
      final auth = AuthRepositoryFake();
      // Simulate having just registered so refreshToken() has a session.
      await auth.register(
        name: 'Jane',
        email: 'jane@example.com',
        password: 'secret1',
      );
      return OnboardingViewModel(
        auth: auth,
        workspaces: ws ?? WorkspacesRepositoryFake(),
      );
    }

    test('canSubmit gates on a non-empty workspace name', () async {
      final vm = await make();
      expect(vm.canSubmit, isFalse);
      vm.setName('My Company');
      expect(vm.canSubmit, isTrue);
      vm.dispose();
    });

    test('submit creates the workspace and returns a session', () async {
      final vm = await make();
      vm.setName('My Company');
      final session = await vm.submit();
      expect(session, isNotNull);
      expect(vm.errorMessage, isNull);
      vm.dispose();
    });

    test(
      'MOB-3 a refused create shows the API message and no session',
      () async {
        final vm = await make(ws: _AtLimit());
        vm.setName('Another');
        expect(await vm.submit(), isNull);
        expect(vm.errorMessage, 'You can own at most 10 workspaces.');
        expect(vm.submitting, isFalse);
        vm.dispose();
      },
    );
  });
}
