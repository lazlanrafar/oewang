import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';

/// Shared sizing and colours for the in-form input panels (amount, category,
/// account, date). Every value is measured from Money Manager's panels
/// (D138); the colours are Money Manager's in light mode and fall back to the
/// palette in dark mode, which Money Manager's light values would not fit.
class DrawerMetrics {
  const DrawerMetrics._();

  /// Panel height above the bottom safe-area inset: a 44pt header, a 40pt
  /// currency bar and five 54.5pt key rows. Category and account panels use
  /// it too, so the panel does not jump while the form steps through them.
  static const double height =
      headerHeight + currencyBarHeight + 5 * keyRowHeight;

  /// The calendar is taller: header, month row, weekday row, six 50pt weeks.
  static const double calendarHeight =
      headerHeight + monthRowHeight + weekdayRowHeight + 6 * dayRowHeight;

  static const double headerHeight = 44;
  static const double currencyBarHeight = 40;
  static const double currencyCellWidth = 55;
  static const double keyRowHeight = 54.5;
  static const double gridRowHeight = 55;
  static const double monthRowHeight = 39;
  static const double weekdayRowHeight = 19;
  static const double dayRowHeight = 50;

  /// Money Manager draws its grid lines two device pixels wide at 3x.
  static const double gridLine = 2 / 3;

  /// Panel surface, white in light mode.
  static Color surface(BuildContext context) => context.palette.background;

  /// The grey behind the operator row, the weekday row, days outside the
  /// month and an unfilled end of a grid.
  static Color shade(BuildContext c) => c.palette.panelShade;

  static Color line(BuildContext c) => c.palette.panelLine;

  static Color ink(BuildContext c) => c.palette.panelInk;

  /// Weekday names, and days outside the month or out of range.
  static Color weekdayInk(BuildContext c) => c.palette.panelWeekdayInk;
  static Color outsideDayInk(BuildContext c) => c.palette.panelOutsideDayInk;

  static const Color sunday = OewangColors.panelSunday;
  static const Color saturday = OewangColors.panelSaturday;

  /// Solid header bar (title + actions) and its foreground.
  static const Color header = OewangColors.panelHeader;
  static const Color onHeader = OewangColors.panelOnHeader;

  /// Currency selector bar (Rp / S$ / US$) and its selected cell.
  static const Color currencyBar = OewangColors.panelCurrencyBar;
  static const Color currencyBarSelected =
      OewangColors.panelCurrencyBarSelected;

  /// Filled square behind the selected calendar day.
  static const Color daySelected = OewangColors.panelDaySelected;

  /// The keypad's OK key.
  static const Color ok = OewangColors.panelOk;

  /// The underline of the field being filled, a panel's or a text field's.
  static const Color active = OewangColors.panelActive;
}
