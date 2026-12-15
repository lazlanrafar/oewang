import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:oewang/core/theme/oewang_colors.dart';

/// Typography ported from `packages/ui/src/lib/fonts/registry.ts`.
///
/// - sans   — Hedvig Letters Sans (matches `--font-sans` on web).
/// - currency — Hedvig Letters Serif + tabular-nums for `Rp 1.952.500,00`-style
///   numbers (matches commit cad4a22 on web).
/// - mono   — Geist Mono (matches `--font-mono`).
class OewangFonts {
  const OewangFonts._();

  // The type scale: every size the app draws, by role. Pass one of these as
  // `fontSize`, never a number.

  /// Calendar cell amounts.
  static const double micro = 10;

  /// Badges, small labels, the calendar's weekday row.
  static const double caption = 11;

  /// Subtitles and secondary lines.
  static const double small = 12;

  /// Muted lines, segmented and sub-tab labels, list amounts.
  static const double footnote = 13;

  /// Body text; the default.
  static const double body = 14;

  /// Form fields and the period bar.
  static const double callout = 15;

  /// Empty-state titles, emphasised values.
  static const double subtitle = 16;

  /// Screen titles.
  static const double title = 17;

  /// Day numbers, month headings, the keypad's OK key.
  static const double titleLarge = 18;

  /// The keypad's digits.
  static const double keypad = 19;

  /// The profile name.
  static const double heading = 20;

  /// The keypad's operators, a category's emoji.
  static const double headingLarge = 22;

  /// Large single amounts.
  static const double display = 24;

  /// The Budget tab's remaining amount.
  static const double displayLarge = 26;

  static TextStyle sans({
    double fontSize = body,
    FontWeight fontWeight = FontWeight.w400,
    Color color = OewangColors.foreground,
    double? height,
    double? letterSpacing,
  }) {
    return GoogleFonts.hedvigLettersSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  static TextStyle currency({
    double fontSize = body,
    FontWeight fontWeight = FontWeight.w400,
    Color color = OewangColors.foreground,
    double? height,
    double? letterSpacing,
  }) {
    return GoogleFonts.hedvigLettersSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Geist Mono is the web app's `--font-mono`, but it isn't on Google Fonts.
  /// Falls back to Roboto Mono, the closest geometric mono with full glyph
  /// coverage. Swap if a custom Geist Mono asset is added later.
  static TextStyle mono({
    double fontSize = footnote,
    FontWeight fontWeight = FontWeight.w400,
    Color color = OewangColors.foreground,
  }) {
    return GoogleFonts.robotoMono(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
    );
  }

  static TextTheme textTheme(TextTheme base) {
    return GoogleFonts.hedvigLettersSansTextTheme(base).apply(
      bodyColor: OewangColors.foreground,
      displayColor: OewangColors.foreground,
    );
  }
}
