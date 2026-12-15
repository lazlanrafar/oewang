import 'package:flutter/material.dart';
import 'package:oewang/components/molecules/text_field_dialog.dart';

/// A one-field rename dialog. Null when cancelled or left blank.
Future<String?> showRenameDialog(BuildContext context, String current) =>
    showTextFieldDialog(
      context,
      title: 'Rename',
      confirmLabel: 'Save',
      initial: current,
    );
