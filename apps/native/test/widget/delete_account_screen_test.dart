import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/organisms/settings/delete_account/settings_delete_account_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/data/repositories/users_repository.dart';
import 'package:oewang/data/repositories_fake/users_repository_fake.dart';
import 'package:oewang/domain/models/account_deletion.dart';
import 'package:oewang/domain/models/session.dart';

class _Session extends SessionController {
  int deleted = 0;

  @override
  AsyncValue<Session?> build() => const AsyncData(
    Session(userId: 'u-1', workspaceId: 'ws-family', role: 'viewer'),
  );

  @override
  Future<void> accountDeleted() async {
    deleted++;
    state = const AsyncData(null);
  }
}

void main() {
  testWidgets('OEW-155 a viewer hands a workspace over and deletes the '
      'account', (tester) async {
    final users = UsersRepositoryFake()
      ..shared = const [
        SharedWorkspace(
          id: 'ws-family',
          name: 'Family',
          members: [
            DeletionMember(
              userId: 'u-budi',
              name: 'Budi',
              email: 'budi@example.com',
              role: 'admin',
            ),
          ],
        ),
      ];
    final session = _Session();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          usersRepositoryProvider.overrideWith(
            (ref) => users as UsersRepository,
          ),
          sessionControllerProvider.overrideWith(() => session),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const DeleteAccountScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Button button() =>
        tester.widget<Button>(find.widgetWithText(Button, 'Delete my account'));
    expect(find.text('Family'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.pump();
    expect(button().onPressed, isNull, reason: 'Family has no decision');

    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hand over to Budi'));
    await tester.pumpAndSettle();
    expect(button().onPressed, isNotNull);

    await tester.tap(find.text('Delete my account'));
    await tester.pumpAndSettle();

    final sent = users.deleteCalls.single.single;
    expect((sent.workspaceId, sent.toUserId), ('ws-family', 'u-budi'));
    expect(session.deleted, 1);
    expect(find.text('Your account was deleted.'), findsOneWidget);
  });
}
