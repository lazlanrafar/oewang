import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/password_dialog.dart';
import 'package:oewang/core/theme/app_theme.dart';

Future<String?> _open(WidgetTester tester, TargetPlatform platform) async {
  String? result = 'unset';
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light().copyWith(platform: platform),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showPasswordDialog(
              context,
              title: 'Add a passkey',
              message: 'Enter your current password.',
              confirmLabel: 'Continue',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.text('Enter your current password.'), findsOneWidget);
  await tester.enterText(find.byType(EditableText), ' secret ');
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('iOS: native alert field, password kept as typed', (
    tester,
  ) async {
    final result = await _open(tester, TargetPlatform.iOS);
    expect(result, ' secret ');
  });

  testWidgets('iOS uses the Cupertino field and actions', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light().copyWith(platform: TargetPlatform.iOS),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPasswordDialog(
              context,
              title: 'Add a passkey',
              confirmLabel: 'Continue',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(find.byType(CupertinoDialogAction), findsNWidgets(2));
    expect(find.byType(TextButton), findsOneWidget); // only the opener
  });

  testWidgets('Android: Material dialog with the filled input', (
    tester,
  ) async {
    final result = await _open(tester, TargetPlatform.android);
    expect(result, ' secret ');
  });
}
