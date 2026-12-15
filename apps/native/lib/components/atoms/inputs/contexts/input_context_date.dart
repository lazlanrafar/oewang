import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_header.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_row.dart';
import 'package:oewang/components/atoms/inputs/decorators/input_decorator_date.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// `InputContext.date` — a labelled row that opens the calendar drawer and
/// shows the formatted day. `widget.date` may be null (e.g. an optional due
/// date that hasn't been set yet) — `widget.placeholder` shows instead, and
/// the drawer opens on today so picking one doesn't need an existing value.
Widget buildDateContext(BuildContext context, Input widget) {
  final label = widget.label ?? 'Date';
  return inputSelectRow(
    context,
    widget,
    label: label,
    value: widget.date == null
        ? null
        : DateFormatter.format(widget.date!, pattern: widget.datePattern),
    placeholder: widget.placeholder,
    // Money Manager sets its date a point under its other values.
    fontSize: OewangFonts.body,
    onTap: () => openDateDrawer(
      context,
      id: widget.drawerId ?? label,
      initial: widget.date ?? DateTime.now(),
      firstDate: widget.firstDate,
      lastDate: widget.lastDate,
      onSelected: widget.onDateChanged!,
    ),
  );
}

// ── Calendar drawer ─────────────────────────────────────────────────────────

/// Opens the calendar — shared panel when hosted, else modal.
void openDateDrawer(
  BuildContext context, {
  required String id,
  required DateTime initial,
  required ValueChanged<DateTime> onSelected,
  DateTime? firstDate,
  DateTime? lastDate,
}) {
  final controller = FormDrawerScope.maybeOf(context);
  controller?.open(
    id,
    (_) => CalendarContent(
      initial: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      onSelected: (d) {
        // Close first — onSelected may open the next field's drawer, and
        // that must win over this stale close().
        controller.close();
        onSelected(d);
      },
      onClose: controller.close,
    ),
    height: DrawerMetrics.calendarHeight,
  );
}

/// WMoney-style calendar content: a black "Date / Today / close" header, month
/// navigation, a Sunday-start weekday row (Sun red, Sat blue) and a full-bleed
/// month table that fills the panel. The selected day is a filled square.
/// Tapping a day (or "Today") reports through [onSelected]; never touches the
/// Navigator.
class CalendarContent extends StatefulWidget {
  const CalendarContent({
    required this.initial,
    required this.onSelected,
    this.onClose,
    this.firstDate,
    this.lastDate,
    super.key,
  });

  final DateTime initial;
  final ValueChanged<DateTime> onSelected;
  final VoidCallback? onClose;
  final DateTime? firstDate;
  final DateTime? lastDate;

  @override
  State<CalendarContent> createState() => _CalendarContentState();
}

class _CalendarContentState extends State<CalendarContent> {
  late DateTime _visibleMonth = DateTime(
    widget.initial.year,
    widget.initial.month,
  );
  late final DateTime _selected = _dateOnly(widget.initial);

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  void _stepMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
    });
  }

  @override
  Widget build(BuildContext context) {
    // Money Manager's calendar: fixed rows from the top, its grey filling
    // whatever is left down to the screen edge.
    return ColoredBox(
      color: DrawerMetrics.shade(context),
      child: Column(
        mainAxisSize: MainAxisSize.max,
        children: [
          FormDrawerHeader(
            title: 'Date',
            onClose: widget.onClose,
            actions: [
              FormDrawerHeaderText(
                label: 'Today',
                onPressed: () => widget.onSelected(_dateOnly(DateTime.now())),
              ),
            ],
          ),
          ColoredBox(
            color: DrawerMetrics.surface(context),
            child: SizedBox(
              height: DrawerMetrics.monthRowHeight,
              child: Row(
                children: [
                  _MonthStep(
                    icon: CupertinoIcons.chevron_left,
                    tooltip: 'Previous month',
                    onTap: () => _stepMonth(-1),
                  ),
                  Expanded(
                    child: Text(
                      DateFormat('MMM yyyy').format(_visibleMonth),
                      textAlign: TextAlign.center,
                      style: OewangFonts.sans(
                        color: DrawerMetrics.ink(context),
                        fontSize: OewangFonts.callout,
                      ),
                    ),
                  ),
                  _MonthStep(
                    icon: CupertinoIcons.chevron_right,
                    tooltip: 'Next month',
                    onTap: () => _stepMonth(1),
                  ),
                ],
              ),
            ),
          ),
          const _WeekdayHeader(),
          _MonthGrid(
            month: _visibleMonth,
            selected: _selected,
            firstDate: widget.firstDate,
            lastDate: widget.lastDate,
            onTap: widget.onSelected,
          ),
        ],
      ),
    );
  }
}

class _MonthStep extends StatelessWidget {
  const _MonthStep({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 50,
          height: DrawerMetrics.monthRowHeight,
          child: Icon(icon, size: 20, color: DrawerMetrics.ink(context)),
        ),
      ),
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader();

  @override
  Widget build(BuildContext context) {
    const labels = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final line = BorderSide(
      color: DrawerMetrics.line(context),
      width: DrawerMetrics.gridLine,
    );
    return Container(
      height: DrawerMetrics.weekdayRowHeight,
      decoration: BoxDecoration(
        color: DrawerMetrics.shade(context),
        border: Border(top: line, bottom: line),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Text(
                labels[i],
                textAlign: TextAlign.center,
                style: OewangFonts.sans(
                  fontSize: OewangFonts.caption,
                  color: switch (i) {
                    0 => DrawerMetrics.sunday,
                    6 => DrawerMetrics.saturday,
                    _ => DrawerMetrics.weekdayInk(context),
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.selected,
    required this.onTap,
    this.firstDate,
    this.lastDate,
  });

  final DateTime month; // first day of the visible month
  final DateTime selected;
  final ValueChanged<DateTime> onTap;
  final DateTime? firstDate;
  final DateTime? lastDate;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool _enabled(DateTime d) {
    if (firstDate != null && d.isBefore(_dateOnly(firstDate!))) return false;
    if (lastDate != null && d.isAfter(_dateOnly(lastDate!))) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month);
    final leading = first.weekday % 7; // Sunday-start leading days
    final start = DateTime(month.year, month.month, 1 - leading);

    return Column(
      children: [
        for (var week = 0; week < 6; week++)
          SizedBox(
            height: DrawerMetrics.dayRowHeight,
            child: Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        // DateTime arithmetic, not Duration: a DST change
                        // inside the month would shift a day by an hour.
                        final date = DateTime(
                          start.year,
                          start.month,
                          start.day + week * 7 + col,
                        );
                        return _DayCell(
                          day: date.day,
                          column: col,
                          inMonth: date.month == month.month,
                          selected: date == selected,
                          enabled: _enabled(date),
                          onTap: () => onTap(date),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.column,
    required this.inMonth,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final int day;
  final int column;
  final bool inMonth;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color ink;
    if (selected) {
      ink = DrawerMetrics.onHeader;
    } else if (!inMonth || !enabled) {
      ink = DrawerMetrics.outsideDayInk(context);
    } else {
      ink = switch (column) {
        0 => DrawerMetrics.sunday,
        6 => DrawerMetrics.saturday,
        _ => DrawerMetrics.ink(context),
      };
    }
    final line = BorderSide(
      color: DrawerMetrics.line(context),
      width: DrawerMetrics.gridLine,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? DrawerMetrics.daySelected
              : (inMonth
                    ? DrawerMetrics.surface(context)
                    : DrawerMetrics.shade(context)),
          border: Border(right: line, bottom: line),
        ),
        child: Text(
          '$day',
          style: OewangFonts.sans(color: ink, fontSize: OewangFonts.subtitle),
        ),
      ),
    );
  }
}

/// Modal fallback — opens [CalendarContent] as a fixed-height bottom sheet.
class CalendarPickerSheet {
  const CalendarPickerSheet._();

  static Future<DateTime?> show(
    BuildContext context, {
    required DateTime initial,
    DateTime? firstDate,
    DateTime? lastDate,
  }) {
    return showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: DrawerMetrics.surface(context),
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SizedBox(
          height: DrawerMetrics.calendarHeight,
          child: CalendarContent(
            initial: initial,
            firstDate: firstDate,
            lastDate: lastDate,
            onSelected: (d) => Navigator.of(sheetContext).pop(d),
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    );
  }
}
