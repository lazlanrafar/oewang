import 'package:flutter/material.dart' show ThemeMode;
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/domain/models/push_kind.dart';
import 'package:oewang/domain/models/transaction_settings.dart';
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
  static const _weekStartKey = 'pref.week_start_day';
  static const _startScreenKey = 'pref.start_screen';
  static const _swipeActionKey = 'pref.swipe_action';

  /// Transaction settings kept on this phone (OEW-153). The API has no
  /// resource for them; a value this build does not offer reads as default.
  TransactionSettings readTransactionSettings() {
    String? pick(String key, List<String> allowed) {
      final raw = _prefs.getString(key);
      return allowed.contains(raw) ? raw : null;
    }

    return TransactionSettings.defaults().copyWith(
      weeklyStartDay: pick(_weekStartKey, TransactionSettings.weekStartDays),
      startScreen: pick(_startScreenKey, TransactionSettings.startScreens),
      swipeAction: pick(_swipeActionKey, TransactionSettings.swipeActions),
    );
  }

  Future<void> writeTransactionSettings(TransactionSettings s) async {
    await _prefs.setString(_weekStartKey, s.weeklyStartDay);
    await _prefs.setString(_startScreenKey, s.startScreen);
    await _prefs.setString(_swipeActionKey, s.swipeAction);
  }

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
