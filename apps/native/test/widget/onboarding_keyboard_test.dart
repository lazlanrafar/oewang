import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/auth/auth_onboarding_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/data/repositories_fake/auth_repository_fake.dart';
import 'package:oewang/data/repositories_fake/workspaces_repository_fake.dart';

void main() {
  testWidgets('create workspace fits a small phone with the keyboard up', (
    tester,
  ) async {
    // iPhone SE: 320x568 points, a keyboard of about 260.
    tester.view
      ..physicalSize = const Size(640, 1136)
      ..devicePixelRatio = 2
      ..viewInsets = const FakeViewPadding(bottom: 520);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(AuthRepositoryFake()),
          workspacesRepositoryProvider.overrideWithValue(
            WorkspacesRepositoryFake(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Before the fix the column overflowed here instead of scrolling.
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Continue'), findsOneWidget);
  });
}
