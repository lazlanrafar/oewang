import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/data/services/push/push_service.dart';
import 'package:oewang/data/services/storage/preferences_service.dart';
import 'package:oewang/domain/models/push_kind.dart';

final notificationsViewModelProvider =
    ChangeNotifierProvider.autoDispose<NotificationsViewModel>(
      (ref) => NotificationsViewModel(
        push: ref.watch(pushServiceProvider),
        preferences: ref.watch(preferencesServiceProvider),
      ),
    );

/// This phone's notification settings (PUSH-6, PUSH-7, D143).
class NotificationsViewModel extends ChangeNotifier {
  NotificationsViewModel({
    required PushService push,
    required PreferencesService preferences,
  }) : _push = push,
       reminderOn = preferences.reminderOn,
       reminderMinute = preferences.reminderMinute,
       muted = preferences.mutedPushes;

  final PushService _push;

  bool reminderOn;

  /// Minutes after midnight.
  int reminderMinute;
  Set<PushKind> muted;

  /// False once the phone is known to block the app's notifications.
  bool allowed = true;

  bool _saving = false;
  bool _disposed = false;

  Future<void> checkAllowed() async {
    allowed = await _push.checkAllowed();
    _notify();
  }

  Future<void> setReminder({bool? on, int? minute}) async {
    reminderOn = on ?? reminderOn;
    reminderMinute = minute ?? reminderMinute;
    _notify();
    await _push.setReminder(on: reminderOn, minute: reminderMinute);
  }

  /// Shows the choice at once and takes it back if the API refused it.
  Future<AppError?> setPush(PushKind kind, {required bool on}) async {
    if (_saving) return null;
    _saving = true;
    final before = muted;
    muted = on ? before.difference({kind}) : {...before, kind};
    _notify();
    final error = await _push.setMuted(muted);
    if (error != null) muted = before;
    _saving = false;
    _notify();
    return error;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
