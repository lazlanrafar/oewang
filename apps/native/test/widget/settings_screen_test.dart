import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/organisms/settings/profile/settings_user_profile_header.dart';
import 'package:oewang/components/organisms/settings/settings_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/data/repositories/passkeys_repository.dart';
import 'package:oewang/data/services/passkeys/passkey_authenticator.dart';

class _NoPasskeys extends Fake implements DevicePasskeys {
  @override
  Future<bool> supported() async => false;
}

class _PasskeysRepository extends Fake implements PasskeysRepository {}

void main() {
  testWidgets('Delete Account is last and the only red row', (tester) async {
    tester.view
      ..physicalSize = const Size(1179, 4500)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userProfileProvider.overrideWith((ref) async => null),
          currentWorkspaceProvider.overrideWith((ref) async => null),
          passkeysRepositoryProvider.overrideWithValue(_PasskeysRepository()),
          devicePasskeysProvider.overrideWithValue(_NoPasskeys()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump();

    final rows = tester.widgetList<ListRow>(find.byType(ListRow)).toList();
    expect(rows.last.title, 'Delete Account');
    expect(rows.where((r) => r.destructive), [rows.last]);
    expect(rows.map((r) => r.title), contains('Log out'));
  });
}
