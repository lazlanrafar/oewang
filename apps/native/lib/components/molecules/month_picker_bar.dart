import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// `< Jan 2026 >` bar: a period label between previous and next chevrons.
/// Shared by the Trans. sub-tabs (a month or a year) and Stats (a month, a
/// week range or a year); the caller formats [label].
class MonthPickerBar extends StatelessWidget {
  const MonthPickerBar({
    required this.label,
    required this.onPrev,
    required this.onNext,
    super.key,
  });

  final String label;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final fg = context.palette.foreground;
    // 44pt: the chevrons' minimum tap target.
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            onPressed: onPrev,
            icon: Icon(CupertinoIcons.chevron_left, color: fg),
          ),
          Expanded(
            child: Center(
              child: Text(
                label,
                style: OewangFonts.sans(
                  color: fg,
                  fontSize: OewangFonts.callout,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onNext,
            icon: Icon(CupertinoIcons.chevron_right, color: fg),
          ),
        ],
      ),
    );
  }
}
