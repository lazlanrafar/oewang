import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_metrics.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/input_variant.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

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
    final hint = OewangFonts.sans(
      color: palette.mutedForeground,
      fontSize: OewangFonts.callout,
    );

    switch (variant) {
      case InputVariant.underline:
        final border = UnderlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: palette.border),
        );
        return copyWith(
          hintStyle: hint,
          suffixIcon: suffixIcon,
          filled: true,
          fillColor: palette.background,
          // Same padding as the `Text`-based currency/date/select rows, so a
          // text row lines up with them.
          isDense: true,
          contentPadding: underlineValuePadding,
          // A single-line field is exactly as tall as a select row; a
          // multi-line one grows past it. The decorator adds the underline's
          // 1pt below this.
          constraints: const BoxConstraints(
            minHeight: FormFieldRow.minRowHeight - 1,
          ),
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
        return copyWith(
          hintStyle: hint,
          suffixIcon: suffixIcon,
          filled: true,
          fillColor: palette.background,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: palette.foreground),
          ),
        );
      case InputVariant.filled:
        return copyWith(
          hintStyle: hint.copyWith(color: palette.inputInk),
          suffixIcon: suffixIcon,
          prefixIcon: leadingIcon == null
              ? null
              : Icon(leadingIcon, size: 20, color: palette.inputInk),
          filled: true,
          fillColor: palette.inputFill,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.zero,
            borderSide: BorderSide.none,
          ),
        );
      case InputVariant.none:
        return copyWith(
          hintStyle: hint,
          suffixIcon: suffixIcon,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        );
    }
  }
}
