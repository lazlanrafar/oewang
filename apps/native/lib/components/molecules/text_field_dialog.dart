import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/molecules/confirm_dialog.dart';

/// A one-field alert (rename, current password) that is native on each
/// platform: an iOS alert's own text field and buttons on iOS and macOS, the
/// app's filled input in a Material dialog elsewhere. Null when cancelled or
/// left blank.
Future<String?> showTextFieldDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? message,
  String initial = '',
  String? placeholder,
  bool obscureText = false,
  Iterable<String>? autofillHints,
  TextInputType? keyboardType,
}) => showAdaptiveDialog<String>(
  context: context,
  builder: (_) => _TextFieldDialog(
    title: title,
    confirmLabel: confirmLabel,
    message: message,
    initial: initial,
    placeholder: placeholder,
    obscureText: obscureText,
    autofillHints: autofillHints,
    keyboardType: keyboardType,
  ),
);

class _TextFieldDialog extends StatefulWidget {
  const _TextFieldDialog({
    required this.title,
    required this.confirmLabel,
    required this.message,
    required this.initial,
    required this.placeholder,
    required this.obscureText,
    required this.autofillHints,
    required this.keyboardType,
  });

  final String title;
  final String confirmLabel;
  final String? message;
  final String initial;
  final String? placeholder;
  final bool obscureText;
  final Iterable<String>? autofillHints;
  final TextInputType? keyboardType;

  @override
  State<_TextFieldDialog> createState() => _TextFieldDialogState();
}

class _TextFieldDialogState extends State<_TextFieldDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    // A password is taken as typed; anything else loses stray spaces.
    final text = widget.obscureText
        ? _controller.text
        : _controller.text.trim();
    Navigator.of(context).pop(text.isEmpty ? null : text);
  }

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final cupertino =
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
    final field = cupertino
        ? CupertinoTextField(
            controller: _controller,
            autofocus: true,
            obscureText: widget.obscureText,
            autofillHints: widget.autofillHints,
            keyboardType: widget.keyboardType,
            placeholder: widget.placeholder,
            onSubmitted: (_) => _confirm(),
          )
        : Input(
            controller: _controller,
            variant: InputVariant.filled,
            autofocus: true,
            obscureText: widget.obscureText,
            autofillHints: widget.autofillHints,
            keyboardType: widget.keyboardType,
            hintText: widget.placeholder,
            onSubmitted: (_) => _confirm(),
          );
    return AlertDialog.adaptive(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.message != null) ...[
            Text(widget.message!),
            const SizedBox(height: 12),
          ],
          field,
        ],
      ),
      actions: [
        adaptiveDialogAction(
          context: context,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        adaptiveDialogAction(
          context: context,
          onPressed: _confirm,
          isDefault: true,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
