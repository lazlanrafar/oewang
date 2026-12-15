import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// 5-tab bottom navigation: Trans · Debt · Stats · Accounts · More, as in
/// the old app (Debt came back with D120).
class OewangBottomNav extends StatelessWidget {
  const OewangBottomNav({
    required this.currentIndex,
    required this.onSelect,
    super.key,
    DateTime? month,
  }) : _month = month;

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// Active month shown under the Trans. tab. Defaults to the current month.
  final DateTime? _month;

  static const List<_NavItem> _items = [
    _NavItem(label: 'Trans', icon: CupertinoIcons.book),
    _NavItem(label: 'Debt', icon: CupertinoIcons.arrow_right_arrow_left_circle),
    _NavItem(label: 'Stats', icon: CupertinoIcons.chart_bar),
    _NavItem(label: 'Accounts', icon: CupertinoIcons.creditcard),
    _NavItem(label: 'More', icon: CupertinoIcons.ellipsis),
  ];

  @override
  Widget build(BuildContext context) {
    final month = _month ?? DateTime.now();
    final monthLabel = DateFormat('MM/yyyy').format(month);
    final palette = context.palette;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: _NavButton(
                    item: _items[i],
                    selected: i == currentIndex,
                    onTap: () => onSelect(i),
                    overrideLabel: i == 0 ? monthLabel : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem({required this.label, required this.icon});
  final String label;
  final IconData icon;
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
    this.overrideLabel,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;
  final String? overrideLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = selected ? palette.foreground : palette.mutedForeground;
    final label = overrideLabel ?? item.label;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        child: Semantics(
          button: true,
          selected: selected,
          label: item.label,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(item.icon, color: color, size: 22),
              const SizedBox(height: 2),
              Text(
                label,
                style: OewangFonts.sans(
                  color: color,
                  fontSize: OewangFonts.caption,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
