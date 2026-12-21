import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/stats/stats_screen.dart';
import 'package:oewang/components/organisms/transactions/transactions_yearly_buckets.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/data/services/storage/preferences_service.dart';
import 'package:oewang/domain/models/transaction_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'OEW-153 choices persist and are read back on the next launch',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await PreferencesService.open();
      ProviderContainer launch() => ProviderContainer(
        overrides: [preferencesServiceProvider.overrideWithValue(prefs)],
      );

      final first = launch();
      final before = first.read(transactionSettingsProvider).requireValue;
      expect(before, TransactionSettings.defaults());
      await first
          .read(transactionSettingsProvider.notifier)
          .set(
            before.copyWith(
              weeklyStartDay: 'Monday',
              startScreen: 'Calendar',
              swipeAction: 'Delete',
            ),
          );
      first.dispose();

      final next = launch().read(transactionSettingsProvider).requireValue;
      expect(next.weeklyStartDay, 'Monday');
      expect(next.startScreen, 'Calendar');
      expect(next.swipeAction, 'Delete');
      expect(next.monthlyStartDate, 1);
    },
  );

  test(
    'OEW-153 a value this build does not offer reads as the default',
    () async {
      SharedPreferences.setMockInitialValues({'pref.start_screen': 'Weekly'});
      final prefs = await PreferencesService.open();
      expect(prefs.readTransactionSettings().startScreen, 'Daily');
    },
  );

  test('OEW-153 the week start moves the week range and buckets', () {
    // 2026-06-17 is a Wednesday.
    final wed = DateTime(2026, 6, 17);
    expect(
      rangeFor(wed, StatsPeriod.week, firstWeekday: DateTime.sunday).from,
      DateTime(2026, 6, 14),
    );
    expect(
      rangeFor(wed, StatsPeriod.week, firstWeekday: DateTime.monday).from,
      DateTime(2026, 6, 15),
    );
    // June 2026 starts on a Monday.
    final monday = bucketsForMonth(
      DateTime(2026, 6),
      const [],
      currency: 'IDR',
      firstWeekday: DateTime.monday,
    );
    expect(monday.map((b) => b.start), contains(DateTime(2026, 6)));
    expect(monday.map((b) => b.start), isNot(contains(DateTime(2026, 5, 31))));
    final sunday = bucketsForMonth(
      DateTime(2026, 6),
      const [],
      currency: 'IDR',
    );
    expect(sunday.map((b) => b.start), contains(DateTime(2026, 5, 31)));
  });
}
