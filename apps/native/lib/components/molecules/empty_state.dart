import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// What a list shows when it has no rows: one muted line, centred, with an
/// optional title above it and an optional action below. A list says "none
/// yet" and "none matching" with different words; the caller picks which.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.message,
    this.title,
    this.actionLabel,
    this.onAction,
    this.actionVariant = ButtonVariant.primary,
    super.key,
  });

  final String message;
  final String? title;

  /// Shown only with a non-null [onAction] (a viewer gets no create button).
  final String? actionLabel;
  final VoidCallback? onAction;
  final ButtonVariant actionVariant;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // A scroll view that fills the space, so a PullToRefresh above can pull it.
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(hasScrollBody: false, child: _body(palette)),
      ],
    );
  }

  Widget _body(OewangPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null) ...[
              Text(
                title!,
                textAlign: TextAlign.center,
                style: OewangFonts.sans(
                  color: palette.foreground,
                  fontSize: OewangFonts.subtitle,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: OewangFonts.sans(color: palette.mutedForeground),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              Button(
                label: actionLabel!,
                variant: actionVariant,
                fullWidth: false,
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
