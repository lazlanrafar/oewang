import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// The solid black header bar shared by every input panel: a title on the left,
/// optional [actions], and a close button on the right (white on black, square).
/// [titleWidget], when given, replaces the title text in place (e.g. an
/// inline search field) — the caller is responsible for its own trailing
/// space, no [Spacer] is added alongside it.
class FormDrawerHeader extends StatelessWidget {
  const FormDrawerHeader({
    required this.title,
    this.onClose,
    this.actions = const [],
    this.titleWidget,
    super.key,
  });

  final String title;
  final VoidCallback? onClose;
  final List<Widget> actions;
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: DrawerMetrics.header,
      child: Container(
        height: DrawerMetrics.headerHeight,
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: Row(
          children: [
            if (titleWidget != null)
              Expanded(child: titleWidget!)
            else ...[
              Text(
                title,
                style: OewangFonts.sans(
                  color: DrawerMetrics.onHeader,
                  fontSize: OewangFonts.title,
                ),
              ),
              const Spacer(),
            ],
            ...actions,
            FormDrawerHeaderIcon(
              icon: CupertinoIcons.xmark,
              tooltip: 'Close',
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

/// A white icon button for the panel header, e.g. the pencil that opens the
/// category settings.
class FormDrawerHeaderIcon extends StatelessWidget {
  const FormDrawerHeaderIcon({
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.size = 24,
    super.key,
  });

  final IconData icon;

  /// Glyph size; Money Manager's pencil draws larger than its close X.
  final double size;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Icon(icon, size: size, color: DrawerMetrics.onHeader),
    );
  }
}

/// A text button for the panel header, e.g. the calendar's "Today".
class FormDrawerHeaderText extends StatelessWidget {
  const FormDrawerHeaderText({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Text(
          label,
          style: OewangFonts.sans(
            color: DrawerMetrics.onHeader,
            fontSize: OewangFonts.subtitle,
          ),
        ),
      ),
    );
  }
}
