import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/panel_greys.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';

void main() {
  testWidgets('PanelGreys swaps in the currency picker greys', (tester) async {
    late OewangPalette inside;
    late Color divider;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PanelGreys(
          child: Builder(
            builder: (context) {
              inside = context.palette;
              divider = Theme.of(context).dividerColor;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(inside.muted, OewangColorsLight.panelShade);
    expect(inside.card, OewangColorsLight.panelShade);
    expect(inside.border, OewangColorsLight.panelLine);
    expect(divider, OewangColorsLight.panelLine);
    // Everything else is the app's palette.
    expect(inside.foreground, OewangColorsLight.foreground);
    expect(inside.inputFill, OewangColorsLight.inputFill);
  });

  test('dark mode is unchanged', () {
    final dark = OewangPalette.dark();
    final greys = dark.withPanelGreys();
    expect(greys.muted, dark.muted);
    expect(greys.border, dark.border);
  });
}
