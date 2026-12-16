import 'package:flutter/cupertino.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/core/theme/oewang_palette.dart';

/// A [ListRow] that switches a setting on or off. The whole row is the
/// target, and a screen reader hears one switch.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: subtitle == null ? title : '$title. $subtitle',
    toggled: value,
    onTap: () => onChanged(!value),
    excludeSemantics: true,
    child: ListRow(
      title: title,
      subtitle: subtitle,
      dense: true,
      onTap: () => onChanged(!value),
      trailing: CupertinoSwitch(
        value: value,
        // Not coral: red marks what cannot be undone.
        activeTrackColor: context.palette.foreground,
        thumbColor: value ? context.palette.background : null,
        onChanged: onChanged,
      ),
    ),
  );
}
