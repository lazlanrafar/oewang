import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/core/theme/app_theme.dart';

void main() {
  testWidgets('back shows only when there is somewhere to go back to', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: AppTheme.light(),
        home: const Scaffold(appBar: PageAppBar(title: 'Create workspace')),
      ),
    );
    expect(find.byIcon(CupertinoIcons.chevron_left), findsNothing);

    unawaited(
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            appBar: PageAppBar(title: 'Contacts', backLabel: 'Settings'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.chevron_left), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Create workspace'), findsOneWidget);
  });
}
