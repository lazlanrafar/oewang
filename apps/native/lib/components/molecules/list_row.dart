import 'package:flutter/cupertino.dart';
import 'package:oewang/components/atoms/press_scale.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// The app's list row: optional leading icon, a title, an optional one-line
/// subtitle, and on the right an optional muted [value], a [trailing] widget
/// or a [selected] check. Paints a [OewangPalette.background] card so it sits
/// on the grey grouping backdrop of Settings as well as in plain lists and
/// action sheets. A null or empty [subtitle] keeps the row to one line.
///
/// Variants: [dense] for rows in a tight list (accounts, the sync banner),
/// [destructive] for an action that deletes (coral icon and title).
class ListRow extends StatelessWidget {
  const ListRow({
    required this.title,
    this.icon,
    this.onTap,
    this.onLongPress,
    this.subtitle,
    this.value,
    this.trailing,
    this.trailingLabel,
    this.selected = false,
    this.dense = false,
    this.destructive = false,
    super.key,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;

  /// Short muted text on the right, such as a date.
  final String? value;
  final Widget? trailing;

  /// Accessible text for [trailing] (e.g. "Coming soon"). When set, [trailing]
  /// is dropped from the semantics tree in favour of one merged row label.
  final String? trailingLabel;

  /// Shows a coral check on the right, for the chosen option in a sheet.
  final bool selected;
  final bool dense;
  final bool destructive;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = destructive ? OewangColors.coral : null;
    final sub = subtitle == null || subtitle!.isEmpty ? null : subtitle;
    final label = [
      title,
      if (sub != null) sub,
      if (value != null) value,
      if (trailingLabel != null) trailingLabel,
    ].join('. ');
    return PressScale(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        color: palette.background,
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: dense ? 10 : 16,
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: onTap != null,
                selected: selected,
                label: label,
                excludeSemantics: true,
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        color: tone ?? palette.mutedForeground,
                        size: 22,
                      ),
                      const SizedBox(width: 16),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: OewangFonts.sans(
                              color: tone ?? palette.foreground,
                              fontSize: OewangFonts.callout,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (sub != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OewangFonts.sans(
                                color: palette.mutedForeground,
                                fontSize: OewangFonts.small,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (value != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        value!,
                        style: OewangFonts.sans(
                          color: palette.mutedForeground,
                          fontSize: OewangFonts.footnote,
                        ),
                      ),
                    ],
                    if (selected)
                      const Icon(
                        CupertinoIcons.checkmark,
                        color: OewangColors.coral,
                      ),
                  ],
                ),
              ),
            ),
            if (trailing != null)
              trailingLabel == null
                  ? trailing!
                  : ExcludeSemantics(child: trailing),
          ],
        ),
      ),
    );
  }
}
