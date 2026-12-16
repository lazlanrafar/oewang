import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/section_label.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/molecules/switch_row.dart';
import 'package:oewang/components/organisms/settings/notifications/settings_notifications_view_model.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/domain/models/push_kind.dart';
import 'package:url_launcher/url_launcher.dart';

/// Settings → Notifications: the daily reminder and which pushes this phone
/// gets. Saved on the phone, not the account (D143).
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late final AppLifecycleListener _lifecycle;

  static const _pushes = [
    (
      PushKind.receipts,
      'Receipts and imports',
      'When a receipt or statement has been read',
    ),
    (PushKind.budgets, 'Budget alerts', 'At 80% and 100% of a budget'),
    (
      PushKind.invitations,
      'Invitations',
      'When you are invited to a workspace',
    ),
  ];

  @override
  void initState() {
    super.initState();
    void check() =>
        unawaited(ref.read(notificationsViewModelProvider).checkAllowed());
    // Back from the phone's settings, the answer may be new.
    _lifecycle = AppLifecycleListener(onResume: check);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) check();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _setPush(PushKind kind, {required bool on}) async {
    final error = await ref
        .read(notificationsViewModelProvider)
        .setPush(kind, on: on);
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _pickTime(NotificationsViewModel vm) async {
    final minute = await showModalBottomSheet<int>(
      context: context,
      builder: (_) => _TimeSheet(initial: vm.reminderMinute),
    );
    if (minute != null) await vm.setReminder(minute: minute);
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(notificationsViewModelProvider);
    final isIOS = Theme.of(context).platform == TargetPlatform.iOS;
    return Scaffold(
      appBar: const PageAppBar(title: 'Notifications', backLabel: 'Settings'),
      body: SafeArea(
        child: ColoredBox(
          color: context.palette.border.withValues(alpha: 0.5),
          child: ListView(
            children: [
              if (!vm.allowed)
                ListRow(
                  icon: CupertinoIcons.bell_slash,
                  title: 'Notifications are off',
                  subtitle: isIOS
                      ? 'Tap to allow them in Settings'
                      : "Allow them in the phone's settings",
                  onTap: isIOS
                      ? () => unawaited(launchUrl(Uri.parse('app-settings:')))
                      : null,
                ),
              const SectionLabel('Reminder'),
              SwitchRow(
                title: 'Daily reminder',
                subtitle: "Record the day's transactions",
                value: vm.reminderOn,
                onChanged: (on) => unawaited(vm.setReminder(on: on)),
              ),
              if (vm.reminderOn)
                ListRow(
                  title: 'Time',
                  value: TimeOfDay(
                    hour: vm.reminderMinute ~/ 60,
                    minute: vm.reminderMinute % 60,
                  ).format(context),
                  onTap: () => unawaited(_pickTime(vm)),
                ),
              const SectionLabel('Activity'),
              for (final (kind, title, subtitle) in _pushes)
                SwitchRow(
                  title: title,
                  subtitle: subtitle,
                  value: !vm.muted.contains(kind),
                  onChanged: (on) => unawaited(_setPush(kind, on: on)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The time wheel. Pops the chosen minutes after midnight.
class _TimeSheet extends StatefulWidget {
  const _TimeSheet({required this.initial});

  final int initial;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late int _minute = widget.initial;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 216,
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.time,
            use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
            initialDateTime: DateTime(2000, 1, 1, _minute ~/ 60, _minute % 60),
            onDateTimeChanged: (at) => _minute = at.hour * 60 + at.minute,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Button(
            label: 'Save',
            onPressed: () => Navigator.of(context).pop(_minute),
          ),
        ),
      ],
    ),
  );
}
