import 'package:flutter/material.dart';
import 'package:oewang/components/molecules/text_field_dialog.dart';

/// Asks for the account's current password before a sensitive change, such
/// as adding a passkey (D142). Null when cancelled or left blank.
Future<String?> showPasswordDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? message,
}) => showTextFieldDialog(
  context,
  title: title,
  confirmLabel: confirmLabel,
  message: message,
  placeholder: 'Current password',
  obscureText: true,
  autofillHints: const [AutofillHints.password],
);
