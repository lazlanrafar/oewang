import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/settings/workspace/settings_workspace_switcher_sheet.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/domain/models/user_profile.dart';
import 'package:oewang/domain/models/workspace_membership.dart';

void main() {
  testWidgets('MOB-3 the switcher offers a new workspace', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: WorkspaceSwitcherSheet(
            profile: const UserProfile(
              id: 'u',
              email: 'jane@example.com',
              workspaces: [
                WorkspaceMembership(id: 'ws1', name: 'Home', role: 'owner'),
              ],
              activeWorkspaceId: 'ws1',
            ),
            onPick: (_) async {},
            onNew: () => opened++,
          ),
        ),
      ),
    );

    await tester.tap(find.text('New workspace'));
    await tester.pump();
    expect(opened, 1);
  });
}
