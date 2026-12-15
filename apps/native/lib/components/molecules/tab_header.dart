import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// An icon button in a [TabHeader].
@immutable
class TabHeaderAction {
  const TabHeaderAction({
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
}

/// The header of a bottom-tab root (Trans., Accounts, Debts, Settings): a
/// 48pt row with the title centred on the screen, 17pt w500, and optional
/// icon actions on either side. Sub-screens use `PageAppBar` instead.
class TabHeader extends StatelessWidget {
  const TabHeader({
    required this.title,
    this.leading = const [],
    this.trailing = const [],
    super.key,
  });

  final String title;
  final List<TabHeaderAction> leading;
  final List<TabHeaderAction> trailing;

  @override
  Widget build(BuildContext context) {
    final fg = context.palette.foreground;
    Widget button(TabHeaderAction a) => IconButton(
      tooltip: a.tooltip,
      onPressed: a.onPressed,
      icon: Icon(a.icon, color: fg),
    );
    // Money Manager's spacing, measured: 44pt puts the title where Money Manager's sits.
    return SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            title,
            style: OewangFonts.sans(
              color: fg,
              fontSize: OewangFonts.title,
              fontWeight: FontWeight.w600,
            ),
          ),
          Row(
            children: [
              ...leading.map(button),
              const Spacer(),
              ...trailing.map(button),
            ],
          ),
        ],
      ),
    );
  }
}
