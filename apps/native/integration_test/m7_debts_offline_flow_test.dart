// US-073 on the simulator against a running local stack (DEBT-16, MOB-10):
// a debt payment recorded offline queues, replays once on reconnect, and the
// payment, the debt's remainder and the account balance all match the API.
//
// "Offline" is made inside the test, as M3 does: an interceptor refuses
// every request and the connectivity plugin is answered by the test.
//
//   fvm flutter drive -d <simulator id> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/m7_debts_offline_flow_test.dart \
//     --dart-define-from-file=env/dev.json \
//     --dart-define=M7_PASSWORD=<password>
//
// Each run signs up a new account. Lines starting `M3SHOT <name>` ask the
// host for a simulator screenshot (the M3 host script answers them).

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:oewang/app.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/organisms/auth/auth_onboarding_screen.dart';
import 'package:oewang/components/organisms/auth/auth_register_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/config/env.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/services/push/push_messaging.dart';
import 'package:oewang/data/services/storage/preferences_service.dart';
import 'package:oewang/data/services/storage/secure_storage_service.dart';
import 'package:oewang/domain/models/debt.dart';

const _password = String.fromEnvironment(
  'M7_PASSWORD',
  defaultValue: 'm7-device-flow-pass',
);

/// The device's link to the API, as the test decides it.
class _Net extends Interceptor {
  bool down = false;

  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    if (down) {
      return h.reject(
        DioException.connectionError(requestOptions: o, reason: 'offline'),
      );
    }
    h.next(o);
  }
}

class _NoPush implements PushMessaging {
  @override
  String get platform => 'ios';
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<String?> token() async => null;
  @override
  Stream<String> get tokenRefresh => const Stream.empty();
  @override
  Stream<String?> get tapped => const Stream.empty();
  @override
  Future<String?> launchedFrom() async => null;
  @override
  Future<void> scheduleDaily({
    required int minute,
    required String title,
    required String body,
    required String route,
  }) async {}
  @override
  Future<void> cancelDaily() async {}
}

T _ok<T>(Result<T, AppError> r) => switch (r) {
  Success(:final value) => value,
  Failure(:final error) => throw StateError('API refused: ${error.message}'),
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final net = _Net();
  var connected = true;
  MockStreamHandlerEventSink? connectivity;

  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      if (finder.evaluate().isNotEmpty) {
        await tester.pump(const Duration(milliseconds: 600));
        return;
      }
    }
    debugPrint('M3SHOT zz-timeout');
    fail('timed out waiting for $finder');
  }

  Future<void> shot(WidgetTester tester, String name) async {
    debugPrint('M3SHOT $name');
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f.last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(f.last);
    await tester.pump(const Duration(milliseconds: 500));
  }

  void setOnline({required bool online}) {
    connected = online;
    net.down = !online;
    connectivity?.success([if (online) 'wifi' else 'none']);
  }

  testWidgets('US-073 a debt paid offline lands once and the balance matches', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (_) async => [if (connected) 'wifi' else 'none'],
      )
      ..setMockStreamHandler(
        const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
        MockStreamHandler.inline(
          // Blocks, not arrows: a value returned here is sent to the
          // channel as the answer and breaks its codec.
          onListen: (_, sink) {
            connectivity = sink;
          },
          onCancel: (_) {
            connectivity = null;
          },
        ),
      );
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity'),
          null,
        )
        ..setMockStreamHandler(
          const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
          null,
        );
    });

    await Firebase.initializeApp();
    await SecureStorageService().clear();
    final prefs = await PreferencesService.open();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          envProvider.overrideWithValue(EnvConfig.fromDefines()),
          preferencesServiceProvider.overrideWithValue(prefs),
          pushMessagingProvider.overrideWithValue(_NoPush()),
        ],
        child: const OewangApp(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OewangApp)),
    );
    container.read(apiClientProvider).dioForTest.interceptors.insert(0, net);

    // 1. A new account and workspace.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await waitFor(tester, find.text('Login'));
    await tester.tap(find.text('Sign up'));
    await waitFor(tester, find.text('Create account'));
    Finder field(int i) => find
        .descendant(
          of: find.byType(RegisterScreen),
          matching: find.byType(TextField),
        )
        .at(i);
    await tester.enterText(field(0), 'M7 Debts');
    await tester.enterText(field(1), 'm7-$stamp@oewang.local');
    await tester.enterText(field(2), _password);
    await tester.enterText(field(3), _password);
    await tester.pump();
    await tapVisible(tester, find.text('Create account'));
    await waitFor(tester, find.text('Create workspace'));
    await tester.enterText(
      find
          .descendant(
            of: find.byType(OnboardingScreen),
            matching: find.byType(TextField),
          )
          .first,
      'M7 $stamp',
    );
    await tester.pump();
    await tapVisible(tester, find.text('Continue'));
    await waitFor(tester, find.text('Trans.'));

    // 2. Online: a contact and a debt of 100,000 the user owes them.
    final wallets = container.read(walletsRepositoryProvider);
    final debts = container.read(debtsRepositoryProvider);
    final wallet = _ok(await wallets.list()).first;
    final before = wallet.balance;
    final contact = _ok(
      await container
          .read(contactsRepositoryProvider)
          .create(name: 'Budi M7 $stamp'),
    );
    final debt = _ok(
      await debts.create(
        NewDebtDraft(
          contactId: contact.id,
          type: DebtType.payable,
          amount: Decimal.fromInt(100000),
        ),
      ),
    );
    debugPrint('M7INFO wallet ${wallet.name} before $before');

    await tester.tap(find.text('Debt').last);
    await waitFor(tester, find.text(contact.name));
    await shot(tester, 'm7-01-debt-listed');

    // 3. Offline: record a payment of 40,000 from the account.
    setOnline(online: false);
    await tester.pump(const Duration(milliseconds: 500));
    await tapVisible(tester, find.text(contact.name));
    await waitFor(tester, find.text('Record payment'));
    await tester.tap(find.text('Record payment').last);
    await waitFor(tester, find.text('Pay'));
    await tapVisible(tester, find.text('Amount'));
    await waitFor(tester, find.byType(AmountKeypad));
    for (final d in '40000'.split('')) {
      await tester.tap(
        find.descendant(of: find.byType(AmountKeypad), matching: find.text(d)),
      );
      await tester.pump();
    }
    await tester.tap(
      find.descendant(of: find.byType(AmountKeypad), matching: find.text('OK')),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tapVisible(tester, find.text('Account'));
    await waitFor(tester, find.text(wallet.name));
    await tapVisible(tester, find.text(wallet.name));
    await shot(tester, 'm7-02-payment-offline');
    await tapVisible(tester, find.text('Pay'));
    for (var i = 0; i < 50 && find.text('Pay').evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final sync = container.read(syncServiceProvider);
    final ws = sync.workspaceId!;
    final queued = await sync.db.entries(ws);
    debugPrint('M7INFO queued offline: ${queued.length}');
    expect(queued, isNotEmpty, reason: 'the payment did not queue offline');
    await shot(tester, 'm7-03-queued');

    // 4. Back online: the queue replays and empties.
    setOnline(online: true);
    final end = DateTime.now().add(const Duration(seconds: 60));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 300));
      if ((await sync.db.entries(ws)).isEmpty) break;
    }
    expect(
      await sync.db.entries(ws),
      isEmpty,
      reason: 'the queue never emptied',
    );
    await shot(tester, 'm7-04-replayed');

    // 5. The API's own numbers: one payment, the remainder, the balance.
    final payments = _ok(await debts.payments(debt.id));
    final remaining = _ok(
      await debts.list(),
    ).firstWhere((d) => d.id == debt.id).remainingAmount.amount;
    final after = _ok(
      await wallets.list(),
    ).firstWhere((w) => w.id == wallet.id).balance;
    debugPrint(
      'M7INFO payments ${payments.length} '
      '(${payments.map((p) => p.amount.amount).join(', ')}) '
      'remaining $remaining balance $before -> $after',
    );
    expect(payments, hasLength(1), reason: 'the payment did not land once');
    expect(payments.single.amount.amount, Decimal.fromInt(40000));
    expect(remaining, Decimal.fromInt(60000));
    expect(after, before - Decimal.fromInt(40000));
  });
}
