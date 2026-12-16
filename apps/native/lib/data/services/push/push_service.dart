import 'dart:async';

import 'package:oewang/core/logging/app_logger.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/router/push_route.dart';
import 'package:oewang/data/repositories/device_tokens_repository.dart';
import 'package:oewang/data/services/push/push_messaging.dart';
import 'package:oewang/data/services/storage/preferences_service.dart';
import 'package:oewang/domain/models/push_kind.dart';
import 'package:oewang/domain/models/session.dart';

final _log = createLogger('push');

/// Keeps this device registered for push while a session is in a workspace,
/// and opens the screen a tapped push names (PUSH-1, D116).
///
/// The token is registered each time the session enters a workspace (sign-in,
/// creating, joining or switching to one): both device-token routes need a
/// workspace session, because the change is audited there. It is removed on
/// sign-out, before the session's tokens are cleared.
///
/// The phone's own notification settings go through here too: the kinds it
/// mutes travel with the registration (PUSH-6), and the daily reminder is
/// scheduled on the phone while someone is signed in (PUSH-7).
class PushService {
  PushService({
    required PushMessaging messaging,
    required DeviceTokensRepository deviceTokens,
    required PreferencesService preferences,
    required void Function(String location) open,
  }) : _messaging = messaging,
       _deviceTokens = deviceTokens,
       _preferences = preferences,
       _open = open;

  final PushMessaging _messaging;
  final DeviceTokensRepository _deviceTokens;
  final PreferencesService _preferences;
  final void Function(String location) _open;
  final _subs = <StreamSubscription<Object?>>[];

  /// The workspace the device was last registered from; null when signed
  /// out or in none.
  String? _workspaceId;

  /// This device's FCM token, once known. Memory only, never logged.
  String? _token;

  /// Null until the person has been asked.
  bool? _allowed;

  bool _started = false;

  /// Wires taps and token refresh. Runs once; later calls do nothing.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _subs
      ..add(_messaging.tapped.listen((route) => _open(pushLocation(route))))
      ..add(
        _messaging.tokenRefresh.listen((token) async {
          _token = token;
          if (_workspaceId != null) await _register(token);
        }),
      );
    final launched = await _messaging.launchedFrom();
    if (launched != null) _open(pushLocation(launched));
  }

  /// Called on every session change.
  Future<void> sessionChanged(Session? session) async {
    final workspaceId = (session?.hasWorkspace ?? false)
        ? session!.workspaceId
        : null;
    if (workspaceId == _workspaceId) return;
    _workspaceId = workspaceId;
    if (workspaceId == null) return _remind();
    try {
      // Asked once the person is in a workspace, not on the sign-in screen.
      _allowed ??= await _messaging.requestPermission();
    } on Exception {
      _log.warn('push unavailable');
      return;
    }
    await _enable(workspaceId);
  }

  Future<void> _enable(String workspaceId) async {
    if (!(_allowed ?? false)) return;
    // Every time, so the reminder follows the phone's clock and time zone.
    await _remind();
    try {
      final token = _token ??= await _messaging.token();
      // A newer change may have landed while waiting on the platform.
      if (token != null && _workspaceId == workspaceId) await _register(token);
    } on Exception {
      // Push is a convenience: no FCM (or no Firebase) never blocks sign-in.
      _log.warn('push unavailable');
    }
  }

  /// Removes this device from the API. Call while the session still holds
  /// its tokens; a failure never blocks signing out.
  Future<void> signingOut() async {
    _workspaceId = null;
    await _remind();
    final token = _token;
    if (token == null) return;
    final res = await _deviceTokens.unregister(token);
    if (res.isErr) _log.warn('device token not removed');
  }

  /// Whether the phone lets the app notify. Asks if it never has; once
  /// answered, reads the phone's setting, which may have changed since.
  Future<bool> checkAllowed() async {
    final before = _allowed;
    try {
      _allowed = await _messaging.requestPermission();
    } on Exception {
      _log.warn('push unavailable');
      return false;
    }
    final workspaceId = _workspaceId;
    if (before != true && workspaceId != null) await _enable(workspaceId);
    return _allowed!;
  }

  Future<void> setReminder({required bool on, required int minute}) async {
    await _preferences.writeReminder(on: on, minute: minute);
    await _remind();
  }

  /// Saves the kinds this phone mutes and tells the API. Keeps the old choice
  /// and returns the error when the API did not take it. With no token yet
  /// the choice goes out with the first registration.
  Future<AppError?> setMuted(Set<PushKind> muted) async {
    final before = _preferences.mutedPushes;
    await _preferences.writeMutedPushes(muted);
    final token = _token;
    if (token == null || _workspaceId == null) return null;
    final error = await _register(token);
    if (error != null) await _preferences.writeMutedPushes(before);
    return error;
  }

  /// Sets or clears the phone's daily reminder to match the session, the
  /// permission and the preference.
  Future<void> _remind() async {
    try {
      if (_workspaceId != null &&
          (_allowed ?? false) &&
          _preferences.reminderOn) {
        await _messaging.scheduleDaily(
          minute: _preferences.reminderMinute,
          title: 'Anything to record today?',
          body: 'Add what you spent and earned before you forget.',
          route: '/transactions',
        );
      } else {
        await _messaging.cancelDaily();
      }
    } on Exception {
      _log.warn('daily reminder not set');
    }
  }

  Future<AppError?> _register(String token) async {
    final res = await _deviceTokens.register(
      token: token,
      platform: _messaging.platform,
      muted: _preferences.mutedPushes,
    );
    if (res.isErr) _log.warn('device token not registered');
    return res.fold((_) => null, (error) => error);
  }

  Future<void> dispose() async {
    for (final sub in _subs) {
      await sub.cancel();
    }
  }
}
