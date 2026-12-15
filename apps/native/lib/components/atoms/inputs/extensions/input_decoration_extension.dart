import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/input_variant.dart';
import 'package:oewang/core/theme/oewang_palette.dart';

/// Applies the visual [InputVariant] (border + fill + padding) on top of a
/// style's base [InputDecoration], so styles stay about *behaviour* and the
/// variant owns the *look*.
extension InputDecorationVariant on InputDecoration {
  InputDecoration withVariant(
    InputVariant variant,
    OewangPalette palette, {
    Widget? suffixIcon,
    IconData? leadingIcon,
  }) {
    final hint = inputTextStyle(palette.mutedForeground);
    // Every variant is dense with 11pt above and below the 22pt line, so a
    // field is 44pt like a select row and a button; an icon is held inside.
    final sized = copyWith(
      isDense: true,
      suffixIcon: suffixIcon,
      suffixIconConstraints: inputIconConstraints,
      prefixIconConstraints: inputIconConstraints,
    );

    switch (variant) {
      case InputVariant.underline:
        final border = UnderlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: palette.border),
        );
        return sized.copyWith(
          hintStyle: hint,
          filled: true,
          fillColor: palette.background,
          // Same padding as the `Text`-based currency/date/select rows, so a
          // text row lines up with them.
          contentPadding: underlineValuePadding,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: DrawerMetrics.active),
          ),
        );
      case InputVariant.outlined:
        final border = OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: palette.border),
        );
        return sized.copyWith(
          hintStyle: hint,
          filled: true,
          fillColor: palette.background,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: palette.foreground),
          ),
        );
      case InputVariant.filled:
        return sized.copyWith(
          hintStyle: hint.copyWith(color: palette.inputInk),
          prefixIcon: leadingIcon == null
              ? null
              : Icon(leadingIcon, size: 20, color: palette.inputInk),
          filled: true,
          fillColor: palette.inputFill,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.zero,
            borderSide: BorderSide.none,
          ),
        );
      case InputVariant.none:
        return sized.copyWith(
          hintStyle: hint,
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        );
    }
  }
}
