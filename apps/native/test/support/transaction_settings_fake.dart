import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/domain/models/transaction_settings.dart';

/// Transaction settings without the phone's preferences: [settings], or the
/// defaults.
Override transactionSettingsOverride([TransactionSettings? settings]) =>
    transactionSettingsProvider.overrideWith(
      () => _Fixed(settings ?? TransactionSettings.defaults()),
    );

class _Fixed extends TransactionSettingsController {
  _Fixed(this._settings);

  final TransactionSettings _settings;

  @override
  AsyncValue<TransactionSettings> build() => AsyncData(_settings);

  @override
  Future<void> set(TransactionSettings settings) async =>
      state = AsyncData(settings);
}
