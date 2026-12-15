import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// One choice inside an [OewangSegmentedTabs].
@immutable
class SegmentItem<T> {
  const SegmentItem({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// The app's one segmented control, drawn like the old app's Stats / Budget /
/// Note pills: a card-coloured track with a 2px inset, 32pt segments, the
/// selected one filled in the primary colour, labels 13pt w500. Square
/// corners to match the app's flat look.
///
/// Each segment is drawn 32pt tall but takes taps over [_hitHeight], so the
/// track sits centred in a 44pt row; [padding] is the space around that row.
///
/// Generic over the value type so it can drive transaction types, debt types,
/// feedback types, or any other small set of mutually-exclusive options.
class OewangSegmentedTabs<T> extends StatelessWidget {
  const OewangSegmentedTabs({
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    super.key,
  });

  final List<SegmentItem<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Placement only: the space around the 44pt row.
  final EdgeInsetsGeometry padding;

  static const double _segmentHeight = 32;
  static const double _inset = 2;
  static const double _hitHeight = 44;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: padding,
      child: SizedBox(
        height: _hitHeight,
        child: Stack(
          children: [
            // The track: 32pt segments plus the 2px inset above and below.
            Center(
              child: Container(
                height: _segmentHeight + _inset * 2,
                color: palette.card,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _inset),
              child: Row(
                children: [
                  for (final segment in segments)
                    Expanded(
                      child: _Segment(
                        item: segment,
                        selected: segment.value == selected,
                        onTap: () => onChanged(segment.value),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Segment<T> extends StatelessWidget {
  const _Segment({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final SegmentItem<T> item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final textColor = selected
        ? palette.primaryForeground
        : palette.mutedForeground;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            height: OewangSegmentedTabs._segmentHeight,
            alignment: Alignment.center,
            color: selected ? palette.primary : Colors.transparent,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.icon != null) ...[
                  Icon(item.icon, size: 16, color: textColor),
                  const SizedBox(width: 6),
                ],
                Text(
                  item.label,
                  style: OewangFonts.sans(
                    color: textColor,
                    fontSize: OewangFonts.footnote,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
