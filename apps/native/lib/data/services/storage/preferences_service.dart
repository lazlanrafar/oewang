import 'package:flutter/material.dart' show ThemeMode;
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/domain/models/push_kind.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Typed wrapper around [SharedPreferences] for the small set of user
/// preferences the app persists across restarts.
class PreferencesService {
  PreferencesService(this._prefs);

  static Future<PreferencesService> open() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferencesService(prefs);
  }

  final SharedPreferences _prefs;

  static const _themeModeKey = 'pref.theme_mode';
  static const _transactionColorSchemeKey = 'pref.transaction_color_scheme';
  static const _reminderOnKey = 'pref.daily_reminder_on';
  static const _reminderMinuteKey = 'pref.daily_reminder_minute';
  static const _mutedPushesKey = 'pref.muted_pushes';

  ThemeMode readThemeMode() {
    final raw = _prefs.getString(_themeModeKey);
    return switch (raw) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }

  Future<void> writeThemeMode(ThemeMode mode) async {
    await _prefs.setString(_themeModeKey, switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    });
  }

  TransactionColorScheme readTransactionColorScheme() {
    final raw = _prefs.getString(_transactionColorSchemeKey);
    return TransactionColorScheme.fromSetting(raw);
  }

  Future<void> writeTransactionColorScheme(TransactionColorScheme scheme) =>
      _prefs.setString(_transactionColorSchemeKey, scheme.settingValue);

  /// The daily reminder (PUSH-7): on, at 19:00, until the person says
  /// otherwise.
  bool get reminderOn => _prefs.getBool(_reminderOnKey) ?? true;

  /// Minutes after midnight, on the phone's clock.
  int get reminderMinute => _prefs.getInt(_reminderMinuteKey) ?? 19 * 60;

  Future<void> writeReminder({required bool on, required int minute}) async {
    await _prefs.setBool(_reminderOnKey, on);
    await _prefs.setInt(_reminderMinuteKey, minute);
  }

  /// The kinds of push switched off on this phone (PUSH-6).
  Set<PushKind> get mutedPushes {
    final names = _prefs.getStringList(_mutedPushesKey) ?? const [];
    return {
      for (final kind in PushKind.values)
        if (names.contains(kind.name)) kind,
    };
  }

  Future<void> writeMutedPushes(Set<PushKind> muted) => _prefs.setStringList(
    _mutedPushesKey,
    [for (final kind in muted) kind.name],
  );
}
