import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/extensions/input_decoration_extension.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/atoms/inputs/input_style.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// `InputContext.text` / `InputContext.accounts` — a typed [TextFormField]
/// styled by the resolved [InputStyle] and the [InputVariant] border. The
/// password reveal toggle ([obscured] / [onToggleObscure]) and [controller] are
/// owned by the `Input` state.
Widget buildTextContext(
  BuildContext context,
  Input widget, {
  required TextEditingController controller,
  required bool obscured,
  required VoidCallback onToggleObscure,
  FocusNode? focusNode,
}) {
  final palette = context.palette;
  final style = InputStyleResolver.resolve(widget.context);

  final Widget? suffixIcon = widget.obscureText
      ? IconButton(
          tooltip: obscured ? 'Show password' : 'Hide password',
          onPressed: onToggleObscure,
          icon: Icon(
            obscured ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
            size: 18,
            color: palette.mutedForeground.withValues(alpha: 0.6),
          ),
        )
      : null;

  var base = style.decoration(context);
  if (widget.hintText != null) base = base.copyWith(hintText: widget.hintText);

  final multiline = widget.maxLines != 1;
  Widget textField({Widget? suffixIcon}) => TextFormField(
    controller: controller,
    focusNode: focusNode,
    autofocus: widget.autofocus,
    obscureText: obscured,
    maxLines: obscured ? 1 : widget.maxLines,
    minLines: widget.minLines,
    keyboardType:
        widget.keyboardType ??
        (multiline ? TextInputType.multiline : style.keyboardType()),
    inputFormatters: style.formatters(),
    validator: style.validator(),
    autofillHints: widget.autofillHints,
    // A real text field and the shared drawer panel (amount/date/select) are
    // two competing input surfaces; opening the keyboard here must close
    // whichever drawer panel is showing so only one is ever on screen.
    onTap: () {
      FormDrawerScope.maybeOf(context)?.close();
      widget.onTap?.call();
    },
    onChanged: widget.onChanged,
    onFieldSubmitted: widget.onSubmitted,
    style: OewangFonts.sans(
      color: palette.foreground,
      fontSize: OewangFonts.callout,
    ),
    decoration: base.withVariant(
      widget.variant,
      palette,
      suffixIcon: suffixIcon,
    ),
  );

  final node = focusNode;
  final field = widget.clearable && node != null
      ? ListenableBuilder(
          listenable: node,
          builder: (_, _) => textField(
            suffixIcon: node.hasFocus
                ? IconButton(
                    tooltip: 'Clear',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      controller.clear();
                      widget.onChanged?.call('');
                    },
                    icon: Icon(
                      CupertinoIcons.clear_circled_solid,
                      size: 18,
                      color: palette.mutedForeground,
                    ),
                  )
                : suffixIcon,
          ),
        )
      : textField(suffixIcon: suffixIcon);

  if (widget.label == null) return field;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        widget.label!,
        style: OewangFonts.sans(
          color: palette.foreground,
          fontSize: OewangFonts.footnote,
          fontWeight: FontWeight.w500,
        ),
      ),
      const SizedBox(height: 6),
      field,
    ],
  );
}
