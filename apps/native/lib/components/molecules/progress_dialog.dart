import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// A platform-native "working on it" alert, the same chrome as
/// [showConfirmDialog]: a spinner over one line of text, no actions, and no
/// way to dismiss it. The caller pops it from the root navigator when the
/// work ends; the returned future completes then.
Future<void> showProgressDialog(BuildContext context, String label) =>
    showAdaptiveDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog.adaptive(
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator.adaptive(),
                const SizedBox(height: 12),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: OewangFonts.sans(color: ctx.palette.foreground),
                ),
              ],
            ),
          ),
        ),
      ),
    );
