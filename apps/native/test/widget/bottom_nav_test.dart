import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/layouts/bottom_nav.dart';
import 'package:oewang/core/theme/app_theme.dart';

void main() {
  testWidgets('only the active tab shows its filled icon', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          bottomNavigationBar: OewangBottomNav(
            currentIndex: 2,
            onSelect: (_) {},
          ),
        ),
      ),
    );
    expect(find.byIcon(CupertinoIcons.chart_bar_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.chart_bar), findsNothing);
    expect(find.byIcon(CupertinoIcons.book), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.book_fill), findsNothing);
  });
}
