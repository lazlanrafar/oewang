import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/switch_row.dart';
import 'package:oewang/components/organisms/settings/notifications/settings_notifications_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/data/repositories_fake/device_tokens_repository_fake.dart';
import 'package:oewang/data/services/push/push_messaging.dart';
import 'package:oewang/data/services/storage/preferences_service.dart';
import 'package:oewang/domain/models/push_kind.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Messaging extends Fake implements PushMessaging {
  _Messaging({required this.allow});
  final bool allow;

  @override
  Future<bool> requestPermission() async => allow;
  @override
  Future<void> cancelDaily() async {}
}

void main() {
  late PreferencesService prefs;

  Future<void> pump(WidgetTester tester, {bool allow = true}) async {
    SharedPreferences.setMockInitialValues({});
    prefs = await PreferencesService.open();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesServiceProvider.overrideWithValue(prefs),
          pushMessagingProvider.overrideWithValue(_Messaging(allow: allow)),
          deviceTokensRepositoryProvider.overrideWithValue(
            DeviceTokensRepositoryFake(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const NotificationsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('everything starts on, the reminder at 7 pm', (tester) async {
    await pump(tester);
    final rows = tester.widgetList<SwitchRow>(find.byType(SwitchRow));
    expect(rows, hasLength(4));
    expect(rows.every((r) => r.value), isTrue);
    expect(find.text('7:00 PM'), findsOneWidget);
    expect(find.text('Notifications are off'), findsNothing);
  });

  testWidgets('the time is picked on a wheel and saved', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Time'));
    await tester.pumpAndSettle();
    tester
        .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
        .onDateTimeChanged(DateTime(2000, 1, 1, 8, 30));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('8:30 AM'), findsOneWidget);
    expect(prefs.reminderMinute, 8 * 60 + 30);
  });

  testWidgets('switching off saves, and hides the time', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Daily reminder'));
    await tester.tap(find.text('Budget alerts'));
    await tester.pumpAndSettle();
    expect(prefs.reminderOn, isFalse);
    expect(prefs.mutedPushes, {PushKind.budgets});
    expect(find.text('Time'), findsNothing);
  });

  testWidgets('says so when the phone blocks notifications', (tester) async {
    await pump(tester, allow: false);
    expect(find.text('Notifications are off'), findsOneWidget);
  });
}
