import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// A labelled form row — a fixed-width muted label on the left and an arbitrary
/// [child] on the right. Shared by every row in the transaction / account forms
/// so spacing and label styling stay consistent.
///
/// Optional behaviours (all default off, so existing callers are unchanged):
/// - [height] gives every row the same fixed height.
/// - [showBorder] draws the row's own full-width bottom border (a divider).
/// - [underline] draws a bottom border under the **value column only** (not the
///   label) — the `InputVariant.underline` look for non-[Input] children. Turns
///   foreground while [focusNode] has focus. Takes precedence over [showBorder].
/// - [focusNode] makes the border black while the field is focused and lets a
///   tap anywhere on the row focus it.
/// - [onTap] runs when the row (label / empty area) is tapped; defaults to
///   focusing [focusNode] when one is given.
/// The line an input's text sits on, fixed rather than left to the font, so
/// 11pt above and below make every input exactly [FormFieldRow.minRowHeight].
const double inputLineHeight = 22;

/// An input's text: the callout size on the fixed [inputLineHeight].
TextStyle inputTextStyle(Color color) => OewangFonts.sans(
  color: color,
  fontSize: OewangFonts.callout,
  height: inputLineHeight / OewangFonts.callout,
);

/// Holds every line of a text field to [inputLineHeight], whatever glyph
/// (an emoji, an accent) it holds.
const inputStrut = StrutStyle(
  fontSize: OewangFonts.callout,
  height: inputLineHeight / OewangFonts.callout,
  forceStrutHeight: true,
);

/// Room for an icon inside a field (the clear button, the search glyph)
/// that keeps it inside the 44pt row; Material would otherwise reserve 48.
const inputIconConstraints = BoxConstraints(minWidth: 40, minHeight: 22);

/// Space around a value above its underline: the line starts 7pt left of the
/// text and the row comes out at [FormFieldRow.minRowHeight].
const underlineValuePadding = EdgeInsets.fromLTRB(7, 11, 0, 11);

/// An underlined value that is not a text field (a select, a chip row): always
/// exactly [FormFieldRow.minRowHeight] tall with its content centred, so a row
/// of chips is as tall as a row of text and every underline sits at the row's
/// foot whatever the font's line height.
Widget underlineValueBox(Widget child) => SizedBox(
  height: FormFieldRow.minRowHeight,
  child: Padding(
    padding: EdgeInsets.only(left: underlineValuePadding.left),
    child: Align(alignment: Alignment.centerLeft, child: child),
  ),
);

class FormFieldRow extends StatelessWidget {
  const FormFieldRow({
    required this.label,
    required this.child,
    this.labelWidth = 84,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 20, 0),
    this.height,
    this.showBorder = false,
    this.underline = false,
    this.focusNode,
    this.onTap,
    super.key,
  });

  static const double minRowHeight = 44;

  final String label;
  final Widget child;
  final double labelWidth;
  final EdgeInsetsGeometry padding;
  final double? height;
  final bool showBorder;
  final bool underline;
  final FocusNode? focusNode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final node = focusNode;
    final tap = onTap ?? node?.requestFocus;
    if (node == null) return _build(context, focused: false, tap: tap);
    return ListenableBuilder(
      listenable: node,
      builder: (context, _) =>
          _build(context, focused: node.hasFocus, tap: tap),
    );
  }

  Widget _build(
    BuildContext context, {
    required bool focused,
    required VoidCallback? tap,
  }) {
    final palette = context.palette;
    final value = underline
        ? DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: focused ? palette.foreground : palette.border,
                ),
              ),
            ),
            child: underlineValueBox(child),
          )
        : child;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(
            label,
            // Hedvig runs wider than SF Pro: 13pt sets a label about as wide
            // as Money Manager's 15pt, where matching cap height made it wider.
            style: OewangFonts.sans(
              color: palette.mutedForeground,
              fontSize: OewangFonts.footnote,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(child: value),
      ],
    );

    Widget body = height != null
        ? SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: row,
            ),
          )
        : ConstrainedBox(
            // Money Manager's form rhythm: every row is at least 44pt.
            constraints: const BoxConstraints(minHeight: minRowHeight),
            child: Padding(padding: padding, child: row),
          );

    if (!underline && (showBorder || focusNode != null)) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: focused ? palette.foreground : palette.border,
            ),
          ),
        ),
        child: body,
      );
    }

    if (tap != null) {
      body = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: body,
      );
    }
    return body;
  }
}
