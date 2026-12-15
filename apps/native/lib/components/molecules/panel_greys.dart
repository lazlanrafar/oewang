import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';

/// Gives [child] the currency picker's cool greys (see
/// [OewangPalette.withPanelGreys]), dividers included.
class PanelGreys extends StatelessWidget {
  const PanelGreys({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette.withPanelGreys();
    return Theme(
      data: theme.copyWith(
        dividerColor: palette.border,
        extensions: [
          ...theme.extensions.values.where((e) => e is! OewangPalette),
          palette,
        ],
      ),
      child: child,
    );
  }
}
