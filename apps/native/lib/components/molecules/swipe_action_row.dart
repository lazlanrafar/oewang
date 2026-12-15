import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

// Width of the revealed Delete action (also how far the row slides left).
const double _kDeleteWidth = 96;
// Matches the transaction list row height (≈ vertical:10 padding around text).
const double _kRowHeight = 44;

/// A settings-list row with a red minus toggle that slides the row left to
/// reveal a Delete action, an edit button, and an optional drag handle.
/// Shared by the Categories, Account Group, and Accounts setting lists.
///
/// Tapping the row body while open cancels (re-hides) the Delete action.
/// Pass [dragIndex] to show a drag handle (wrapped in a
/// [ReorderableDragStartListener]); omit it for non-reorderable lists.
class SwipeActionRow extends StatelessWidget {
  const SwipeActionRow({
    required this.title,
    required this.isOpen,
    required this.onToggleOpen,
    required this.onDelete,
    this.onEdit,
    this.leading,
    this.dragIndex,
    super.key,
  });

  final String title;
  final bool isOpen;
  final VoidCallback onToggleOpen;

  /// Null hides the minus toggle and the Delete action, for a role that
  /// cannot write (MOB-5).
  final VoidCallback? onDelete;

  /// Optional edit button; hidden when null.
  final VoidCallback? onEdit;
  final Widget? leading;
  final int? dragIndex;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: _kRowHeight,
      child: Stack(
        children: [
          // Delete action behind, pinned to the right edge.
          if (onDelete != null)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: _kDeleteWidth,
              child: GestureDetector(
                onTap: onDelete,
                child: ColoredBox(
                  color: OewangColors.coral,
                  child: Center(
                    child: Text(
                      'Delete',
                      style: OewangFonts.sans(
                        color: OewangColors.onFill,
                        fontSize: OewangFonts.callout,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // Foreground row — slides left to reveal the Delete action.
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            top: 0,
            bottom: 0,
            left: isOpen ? -_kDeleteWidth : 0,
            right: isOpen ? _kDeleteWidth : 0,
            // Tapping the row body (anywhere but the action buttons) while the
            // Delete action is revealed cancels it.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isOpen ? onToggleOpen : null,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.background,
                  border: Border(bottom: BorderSide(color: palette.border)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      if (onDelete != null)
                        IconButton(
                          tooltip: 'Delete',
                          onPressed: onToggleOpen,
                          icon: const Icon(
                            CupertinoIcons.minus_circle_fill,
                            color: OewangColors.coral,
                            size: 18,
                          ),
                        )
                      else
                        const SizedBox(width: 8),
                      if (leading != null) ...[
                        leading!,
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          style: OewangFonts.sans(color: palette.foreground),
                        ),
                      ),
                      if (onEdit != null)
                        IconButton(
                          tooltip: 'Edit',
                          onPressed: onEdit,
                          icon: Icon(
                            CupertinoIcons.pencil,
                            color: palette.mutedForeground,
                          ),
                        ),
                      if (dragIndex != null)
                        ReorderableDragStartListener(
                          index: dragIndex!,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Icon(
                              CupertinoIcons.line_horizontal_3,
                              color: palette.mutedForeground,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
