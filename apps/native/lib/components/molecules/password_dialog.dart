import 'package:flutter/material.dart';

/// Asks for the account's current password before a sensitive change, such
/// as adding a passkey (D142). Null when cancelled or left blank.
Future<String?> showPasswordDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
}) => showAdaptiveDialog<String>(
  context: context,
  builder: (_) => _PasswordDialog(title, confirmLabel),
);

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog(this.title, this.confirmLabel);

  final String title;
  final String confirmLabel;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final password = _controller.text;
    Navigator.of(context).pop(password.isEmpty ? null : password);
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(widget.title),
    content: Material(
      type: MaterialType.transparency,
      child: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: true,
        autofillHints: const [AutofillHints.password],
        decoration: const InputDecoration(hintText: 'Current password'),
        onSubmitted: (_) => _confirm(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _confirm, child: Text(widget.confirmLabel)),
    ],
  );
}
