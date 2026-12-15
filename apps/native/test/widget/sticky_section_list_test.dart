import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/sticky_section_list.dart';
import 'package:oewang/core/theme/app_theme.dart';

void main() {
  testWidgets('a section header stays on top while its rows scroll', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StickySectionList(
            sections: [
              for (final letter in ['A', 'B'])
                (
                  header: SectionHeader(letter),
                  headerHeight: SectionHeader.height,
                  itemCount: 30,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 44, child: Text('$letter$i')),
                ),
            ],
          ),
        ),
      ),
    );
    final top = tester.getTopLeft(find.byType(StickySectionList)).dy;

    await tester.drag(find.byType(StickySectionList), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('A0'), findsNothing);
    expect(tester.getTopLeft(find.widgetWithText(SectionHeader, 'A')).dy, top);

    // Past A's rows, B takes its place and A is gone.
    await tester.drag(find.byType(StickySectionList), const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(find.text('A'), findsNothing);
    expect(tester.getTopLeft(find.widgetWithText(SectionHeader, 'B')).dy, top);
  });
}
