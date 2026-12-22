// The mobile parity stories against a running local stack: a new workspace
// from the switcher (OEW-148), a foreign-currency account and a transfer
// into it (OEW-152), a transaction's line items, recategorised and added
// online and offline (OEW-117, OEW-149, OEW-157), members invited, re-roled
// and removed (OEW-151), the transaction settings across a relaunch
// (OEW-153), the Summary and Note figures against the API (OEW-154), and the
// plan gates (OEW-140). Every call is OWE1 to the real API.
//
//   docker compose -f infra/docker-compose.yml up        # api on :3002
//   cd apps/native
//   fvm flutter drive -d <simulator> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/m6_parity_flow_test.dart \
//     --dart-define-from-file=env/dev.json \
//     --dart-define=M6_USERS=<stamp> --dart-define=M6_RUN=<stamp> \
//     --dart-define=M6_PASSWORD=<password>
//
// M6_USERS names `m6-owner-<stamp>@oewang.local` and
// `m6-member-<stamp>@oewang.local`; keep it between runs, registering is
// rate limited. Both are made on the first run. M6_RUN is new on every run:
// it names the workspace the run creates, and an account may own 10.
//
// Not covered here: the plan is assigned by an operator in the console, so
// the gates run against a plan the test states (the real plan's own gate is
// checked once, on the scan button); chat answers and receipt status need
// the AI model.
//
// Offline is made inside the test, as in m3: the connectivity plugin's
// channels answer what the test says, and an interceptor refuses requests.
//
// Evidence: at each `snap` the test writes /tmp/oew-m6/req-<name> and holds
// the screen until a host loop takes `xcrun simctl io <udid> screenshot`
// and deletes the file (5 s at most).

import 'dart:async';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:oewang/app.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/layouts/bottom_nav.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/organisms/auth/auth_login_screen.dart';
import 'package:oewang/components/organisms/auth/auth_onboarding_screen.dart';
import 'package:oewang/components/organisms/chat/chat_screen.dart';
import 'package:oewang/components/organisms/settings/currency/settings_currency_picker_screen.dart';
import 'package:oewang/components/organisms/settings/members/settings_members_screen.dart';
import 'package:oewang/components/organisms/settings/settings_screen.dart';
import 'package:oewang/components/organisms/settings/transactions/settings_transactions_screen.dart';
import 'package:oewang/components/organisms/settings/workspace/settings_workspace_card.dart';
import 'package:oewang/components/organisms/settings/workspace/settings_workspace_switcher_sheet.dart';
import 'package:oewang/components/organisms/stats/stats_screen.dart';
import 'package:oewang/components/organisms/transactions/transactions_form_screen.dart';
import 'package:oewang/components/organisms/transactions/transactions_summary_screen.dart';
import 'package:oewang/components/organisms/vault/vault_screen.dart';
import 'package:oewang/components/organisms/wallets/wallets_account_form_screen.dart';
import 'package:oewang/components/organisms/wallets/wallets_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/config/env.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/data/repositories/wallets_repository.dart';
import 'package:oewang/data/repositories_remote/dio_error_mapper.dart';
import 'package:oewang/data/services/push/push_messaging.dart';
import 'package:oewang/data/services/storage/preferences_service.dart';
import 'package:oewang/data/services/storage/secure_storage_service.dart';
import 'package:oewang/domain/models/category.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/new_transaction_draft.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/transaction_settings.dart';

const _users = String.fromEnvironment('M6_USERS');
const _run = String.fromEnvironment('M6_RUN');
const _password = String.fromEnvironment('M6_PASSWORD');
const _owner = 'm6-owner-$_users@oewang.local';
const _member = 'm6-member-$_users@oewang.local';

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

/// Push is not under test, and its permission prompt is a system alert
/// that outlives the app and blanks every simulator screenshot.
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
  Failure(:final error) => throw StateError('API call failed: $error'),
};

// ignore: avoid_print, the device log is the only channel to the host.
void say(String line) => print(line);

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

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
        // A page that has just appeared is still sliding in.
        await tester.pump(const Duration(milliseconds: 600));
        return;
      }
    }
    fail('timed out waiting for $finder');
  }

  Future<void> waitUntil(
    WidgetTester tester,
    FutureOr<bool> Function() done,
    String what, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      if (await done()) return;
      await tester.pump(const Duration(milliseconds: 300));
    }
    fail('timed out waiting for $what');
  }

  Future<void> waitGone(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100; i++) {
      if (finder.evaluate().isEmpty) {
        await tester.pump(const Duration(milliseconds: 400));
        return;
      }
      await tester.pump(const Duration(milliseconds: 200));
    }
    fail('still showing: $finder');
  }

  /// Asks the host loop for a simulator screenshot and holds the screen
  /// until it is taken (or 5 s pass, when no loop runs).
  Future<void> snap(WidgetTester tester, String name) async {
    await tester.pump(const Duration(milliseconds: 400));
    final req = File('/tmp/oew-m6/req-$name');
    try {
      req.writeAsStringSync(name);
    } on FileSystemException {
      say('M6SHOT $name');
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      return;
    }
    for (var i = 0; i < 25 && req.existsSync(); i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Finder inScreen(Type screen, Finder matching) =>
      find.descendant(of: find.byType(screen), matching: matching);

  /// Scrolls [screen]'s first list until [target] is built and on screen.
  Future<void> reveal(
    WidgetTester tester,
    Type screen,
    Finder target, {
    double delta = 200,
  }) async {
    await waitFor(tester, find.byType(screen));
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        delta,
        scrollable: inScreen(screen, find.byType(Scrollable)).first,
        maxScrolls: 60,
      );
    }
    await tester.ensureVisible(target.first);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f.last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(f.last);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> press(WidgetTester tester, Finder button) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 500));
    await tapVisible(tester, button);
  }

  Future<void> saveAndClose(WidgetTester tester, Type screen) async {
    await press(tester, inScreen(screen, find.text('Save')));
    await waitGone(tester, find.byType(screen));
  }

  Future<void> keypad(WidgetTester tester, String digits) async {
    await waitFor(tester, find.byType(AmountKeypad));
    for (final d in digits.split('')) {
      await tester.tap(
        find.descendant(of: find.byType(AmountKeypad), matching: find.text(d)),
      );
      await tester.pump();
    }
    await tester.tap(
      find.descendant(of: find.byType(AmountKeypad), matching: find.text('OK')),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Taps the value area of a labelled form row (right of its label).
  Future<void> tapRow(WidgetTester tester, Type screen, String label) async {
    final l = inScreen(screen, find.text(label)).first;
    await tester.ensureVisible(l);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(tester.getCenter(l) + const Offset(160, 0));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Picks [name] in an open grid picker, which builds only the cells on
  /// screen; a row made in this run sorts last.
  Future<void> pick(WidgetTester tester, String name) async {
    await waitFor(tester, find.byType(GridView));
    final cell = find.descendant(
      of: find.byType(GridView).last,
      matching: find.text(name),
    );
    if (cell.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        cell,
        150,
        scrollable: find
            .descendant(
              of: find.byType(GridView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tapVisible(tester, cell);
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(OewangBottomNav),
        matching: label == 'Trans'
            ? find.byWidgetPredicate(
                (w) =>
                    w is Icon &&
                    (w.icon == CupertinoIcons.book ||
                        w.icon == CupertinoIcons.book_fill),
              )
            : find.text(label),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> back(WidgetTester tester, String backLabel) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find
          .descendant(
            of: find.byType(PageAppBar),
            matching: find.text(backLabel),
          )
          .last,
    );
    await tester.pump(const Duration(milliseconds: 700));
  }

  Future<void> openMore(WidgetTester tester, String title) async {
    await tab(tester, 'More');
    final row = inScreen(SettingsScreen, find.text(title));
    await reveal(tester, SettingsScreen, row);
    await tester.tap(row.first);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> login(WidgetTester tester, String email) async {
    await waitFor(tester, find.byType(LoginScreen));
    final fields = inScreen(LoginScreen, find.byType(TextField));
    await tester.enterText(fields.at(0), email);
    await tester.enterText(fields.at(1), _password);
    await tester.pump();
    await press(tester, inScreen(LoginScreen, find.text('Login')));
  }

  Future<void> logout(WidgetTester tester) async {
    await openMore(tester, 'Log out');
    await waitFor(tester, find.text('Log out').last);
    await tester.tap(find.text('Log out').last);
    await waitFor(tester, find.byType(LoginScreen));
  }

  /// Fills an iOS alert's text field (or the Material dialog's) and taps
  /// [confirm].
  Future<void> dialogText(
    WidgetTester tester,
    String text,
    String confirm,
  ) async {
    await waitFor(tester, find.byType(EditableText));
    await tester.enterText(find.byType(EditableText).last, text);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(confirm).last);
    await tester.pump(const Duration(milliseconds: 600));
  }

  void setOnline({required bool online}) {
    connected = online;
    net.down = !online;
    connectivity?.success([if (online) 'wifi' else 'none']);
  }

  Future<void> pumpApp(WidgetTester tester, List<Override> overrides) async {
    // A new scope, not an update of the old one: every provider starts over
    // and reads what the phone kept, as on a relaunch.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 500));
    final prefs = await PreferencesService.open();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          envProvider.overrideWithValue(EnvConfig.fromDefines()),
          preferencesServiceProvider.overrideWithValue(prefs),
          pushMessagingProvider.overrideWithValue(_NoPush()),
          ...overrides,
        ],
        child: const OewangApp(),
      ),
    );
  }

  testWidgets('OEW-117 148 149 151 152 153 154 157 140 mobile parity', (
    tester,
  ) async {
    expect(_users, isNotEmpty, reason: 'pass --dart-define=M6_USERS');
    expect(_run, isNotEmpty, reason: 'pass --dart-define=M6_RUN');
    expect(_password, isNotEmpty, reason: 'pass --dart-define=M6_PASSWORD');
    Directory('/tmp/oew-m6').createSync(recursive: true);

    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (_) async => [if (connected) 'wifi' else 'none'],
      )
      ..setMockStreamHandler(
        const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
        MockStreamHandler.inline(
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

    // 0. Both people exist; the owner has a workspace of their own. Outside
    // the app's session.
    final setup = ProviderContainer(
      overrides: [envProvider.overrideWithValue(EnvConfig.fromDefines())],
    );
    final auth = setup.read(authRepositoryProvider);
    if ((await auth.login(email: _member, password: _password)).isErr) {
      final reg = await auth.register(
        name: 'M6 Member',
        email: _member,
        password: _password,
      );
      expect(reg.isOk, isTrue, reason: 'member sign-up: $reg');
    }
    await auth.logout();
    if ((await auth.login(email: _owner, password: _password)).isErr) {
      final reg = await auth.register(
        name: 'M6 Owner',
        email: _owner,
        password: _password,
      );
      expect(reg.isOk, isTrue, reason: 'owner sign-up: $reg');
      _ok(
        await setup
            .read(workspacesRepositoryProvider)
            .create(name: 'M6 Owner home', currencyCode: 'IDR'),
      );
    }
    await auth.logout();
    setup.dispose();
    await SecureStorageService().clear();

    await pumpApp(tester, const []);
    var container = ProviderScope.containerOf(
      tester.element(find.byType(OewangApp)),
    );
    container.read(apiClientProvider).dioForTest.interceptors.insert(0, net);
    String? workspace() =>
        container.read(sessionControllerProvider).valueOrNull?.workspaceId;

    await login(tester, _owner);
    await waitFor(tester, find.text('Trans.'));

    // 1. OEW-148: "New workspace" in the switcher creates one and enters it.
    const runName = 'M6 run $_run';
    final before = workspace();
    await tab(tester, 'More');
    await waitFor(
      tester,
      find.descendant(
        of: find.byType(WorkspaceCard),
        matching: find.byType(Text),
      ),
    );
    await tester.tap(find.byType(WorkspaceCard));
    await waitFor(tester, find.text('Switch workspace'));
    final newRow = find.descendant(
      of: find.byType(WorkspaceSwitcherSheet),
      matching: find.text('New workspace'),
    );
    await tester.scrollUntilVisible(
      newRow,
      200,
      scrollable: find
          .descendant(
            of: find.byType(WorkspaceSwitcherSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await snap(tester, '01-switcher-new-workspace');
    await tester.tap(newRow);
    await waitFor(tester, find.byType(OnboardingScreen));
    expect(
      inScreen(OnboardingScreen, find.text('New workspace')),
      findsWidgets,
    );
    expect(
      inScreen(OnboardingScreen, find.textContaining('IDR')),
      findsWidgets,
    );
    await tester.enterText(
      inScreen(OnboardingScreen, find.byType(TextField)).first,
      runName,
    );
    await tester.pump();
    await snap(tester, '02-new-workspace-form');
    await press(tester, inScreen(OnboardingScreen, find.text('Continue')));
    await waitGone(tester, find.byType(OnboardingScreen));
    await waitFor(tester, find.text('Trans.'));
    final runWs = workspace();
    expect(runWs, isNot(before), reason: 'the session moved to the new one');
    final ws = _ok(
      await container.read(workspacesRepositoryProvider).current(),
    );
    expect(ws.name, runName);
    expect(ws.currencyCode, 'IDR');
    await tab(tester, 'More');
    await waitFor(
      tester,
      find.descendant(
        of: find.byType(WorkspaceCard),
        matching: find.text(runName),
      ),
    );
    await snap(tester, '03-in-new-workspace');

    // The run's data, through the app's own repositories.
    const stamp = _run;
    final wallets = container.read(walletsRepositoryProvider);
    final groups = _ok(
      await container.read(walletGroupsRepositoryProvider).list(),
    );
    final groupName = groups.first.name;
    const cashName = 'M6 Cash $stamp';
    const usdName = 'M6 USD $stamp';
    final cash = _ok(
      await wallets.create(
        NewWalletDraft(name: cashName, groupId: groups.first.id),
      ),
    );
    _ok(await wallets.adjust(cash.id, Decimal.parse('500000')));
    final cats = container.read(categoriesRepositoryProvider);
    final food = _ok(
      await cats.create(name: 'M6 Food $stamp', type: CategoryType.expense),
    );
    final home = _ok(
      await cats.create(name: 'M6 Home $stamp', type: CategoryType.expense),
    );
    const note = 'M6 groceries $stamp';
    final tx = _ok(
      await container
          .read(transactionsRepositoryProvider)
          .create(
            NewTransactionDraft(
              type: TransactionType.expense,
              amount: Decimal.parse('100000'),
              date: DateTime.now(),
              walletId: cash.id,
              categoryId: food.id,
              note: note,
            ),
          ),
    );
    final itemsRepo = container.read(transactionItemsRepositoryProvider);
    final coffee = _ok(
      await itemsRepo.create(
        tx.id,
        name: 'Coffee',
        amount: Decimal.parse('20000'),
      ),
    );
    _ok(await itemsRepo.setCategory(tx.id, coffee, food.id));
    _ok(
      await itemsRepo.create(
        tx.id,
        name: 'Bread',
        amount: Decimal.parse('30000'),
      ),
    );
    container.read(transactionsRevisionProvider.notifier).bump();
    container.read(walletsRevisionProvider.notifier).bump();
    Money idr(String v) => Money(amount: Decimal.parse(v), currency: 'IDR');
    Money usd(String v) => Money(amount: Decimal.parse(v), currency: 'USD');

    // 2. OEW-152: an account in USD, in an IDR workspace.
    await tab(tester, 'Accounts');
    await tester.tap(inScreen(WalletsScreen, find.byIcon(CupertinoIcons.add)));
    await waitFor(tester, find.byType(AccountFormScreen));
    await tapRow(tester, AccountFormScreen, 'Group');
    await waitFor(tester, find.text(groupName));
    await tapVisible(tester, find.text(groupName));
    await tester.enterText(
      inScreen(AccountFormScreen, find.byType(TextField)).first,
      usdName,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 300));
    await tapRow(tester, AccountFormScreen, 'Currency');
    await waitFor(tester, find.byType(CurrencyPickerScreen));
    await tester.enterText(
      inScreen(CurrencyPickerScreen, find.byType(TextField)).first,
      'USD',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tapVisible(
      tester,
      inScreen(CurrencyPickerScreen, find.text(r'USD - USA (US$)')),
    );
    await waitGone(tester, find.byType(CurrencyPickerScreen));
    expect(
      inScreen(AccountFormScreen, find.text(r'USD - USA (US$)')),
      findsOneWidget,
    );
    await snap(tester, '04-usd-account-form');
    await saveAndClose(tester, AccountFormScreen);
    final usdWallet = _ok(
      await wallets.list(),
    ).firstWhere((w) => w.name == usdName);
    expect(usdWallet.currency, 'USD');
    Finder walletRow(String name) => find.ancestor(
      of: find.text(name),
      matching: find.byWidgetPredicate((w) => w is ListRow || w is ListTile),
    );
    await reveal(
      tester,
      WalletsScreen,
      inScreen(WalletsScreen, find.text(usdName)),
    );
    expect(
      find.descendant(
        of: walletRow(usdName),
        matching: find.text(usd('0').format()),
      ),
      findsOneWidget,
      reason: 'a USD account shows its balance in USD',
    );

    // A transfer from IDR to USD asks what arrived, in USD.
    await tab(tester, 'Trans');
    await tester.tap(find.byIcon(CupertinoIcons.add).hitTestable().first);
    await waitFor(tester, find.byType(TransactionFormScreen));
    await tester.tap(
      inScreen(TransactionFormScreen, find.text('Transfer')).last,
    );
    await tester.pump(const Duration(milliseconds: 600));
    if (find.byType(AmountKeypad).evaluate().isEmpty) {
      await tapRow(tester, TransactionFormScreen, 'Amount');
    }
    await keypad(tester, '160000');
    await pick(tester, cashName); // From
    await pick(tester, usdName); // To
    await waitFor(
      tester,
      inScreen(TransactionFormScreen, find.text('Received')),
    );
    await tapRow(tester, TransactionFormScreen, 'Received');
    await keypad(tester, '10');
    await tester.enterText(
      inScreen(TransactionFormScreen, find.byType(TextField)).first,
      'M6 to USD $stamp',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 400));
    await snap(tester, '05-transfer-received');
    await saveAndClose(tester, TransactionFormScreen);
    final after = {for (final w in _ok(await wallets.list())) w.id: w};
    expect(after[usdWallet.id]!.balance, Decimal.parse('10'));
    expect(after[cash.id]!.balance, Decimal.parse('240000'));
    await tab(tester, 'Accounts');
    await reveal(
      tester,
      WalletsScreen,
      inScreen(WalletsScreen, find.text(usdName)),
    );
    await waitFor(
      tester,
      find.descendant(
        of: walletRow(usdName),
        matching: find.text(usd('10').format()),
      ),
    );
    expect(
      find.descendant(
        of: walletRow(cashName),
        matching: find.text(idr('240000').format()),
      ),
      findsOneWidget,
    );
    await snap(tester, '06-accounts-usd-balance');

    // 3. OEW-117: the transaction's items in its form, with name, category
    // and amount.
    await tab(tester, 'Trans');
    await waitFor(tester, find.text(note));
    await tester.tap(find.text(note).last);
    await waitFor(tester, find.byType(TransactionFormScreen));
    final itemsLabel = inScreen(TransactionFormScreen, find.text('Items'));
    await reveal(tester, TransactionFormScreen, itemsLabel);
    Finder itemRow(String name) => find.ancestor(
      of: inScreen(TransactionFormScreen, find.text(name)),
      matching: find.byType(ListRow),
    );
    Finder inItem(String name, String text) =>
        find.descendant(of: itemRow(name).first, matching: find.text(text));
    await reveal(
      tester,
      TransactionFormScreen,
      inScreen(TransactionFormScreen, find.text('Bread')),
    );
    expect(inItem('Coffee', food.name), findsOneWidget);
    expect(inItem('Coffee', idr('20000').format()), findsOneWidget);
    expect(inItem('Bread', 'No category'), findsOneWidget);
    expect(inItem('Bread', idr('30000').format()), findsOneWidget);
    await snap(tester, '07-items-in-form');

    Future<Map<String, String?>> apiItems() async => {
      for (final i in _ok(await itemsRepo.list(tx.id))) i.name: i.categoryId,
    };

    // OEW-117: move Bread to Home.
    await tapVisible(
      tester,
      inScreen(TransactionFormScreen, find.text('Bread')),
    );
    await pick(tester, home.name);
    await waitFor(tester, inItem('Bread', home.name));
    await waitUntil(
      tester,
      () async => (await apiItems())['Bread'] == home.id,
      'Bread in Home on the API',
    );
    await snap(tester, '08-item-recategorised');

    // OEW-157: clear Coffee's own category.
    await tapVisible(
      tester,
      inScreen(TransactionFormScreen, find.text('Coffee')),
    );
    await pick(tester, 'No category');
    await waitFor(tester, inItem('Coffee', 'No category'));
    await waitUntil(
      tester,
      () async =>
          (await apiItems()).containsKey('Coffee') &&
          (await apiItems())['Coffee'] == null,
      'Coffee with no category on the API',
    );
    await snap(tester, '09-item-category-cleared');

    // OEW-157: add an item online.
    Future<void> addItem(String name, String amount) async {
      final add = inScreen(TransactionFormScreen, find.text('Add item'));
      await reveal(tester, TransactionFormScreen, add);
      await tester.tap(add.last);
      await tester.pump(const Duration(milliseconds: 500));
      await dialogText(tester, name, 'Next');
      await dialogText(tester, amount, 'Add');
      await waitFor(tester, inScreen(TransactionFormScreen, find.text(name)));
    }

    await addItem('Milk', '10000');
    await waitUntil(
      tester,
      () async => (await apiItems()).containsKey('Milk'),
      'Milk on the API',
    );
    await reveal(
      tester,
      TransactionFormScreen,
      inScreen(TransactionFormScreen, find.text('Milk')),
    );
    expect(inItem('Milk', idr('10000').format()), findsOneWidget);

    // OEW-149, OEW-157 offline: add an item and recategorise one, then the
    // queue replays them once the signal is back.
    final sync = container.read(syncServiceProvider);
    setOnline(online: false);
    await waitUntil(tester, () => !sync.online, 'the app to see offline');
    await addItem('Eggs', '5000');
    await tapVisible(
      tester,
      inScreen(TransactionFormScreen, find.text('Milk')),
    );
    await pick(tester, food.name);
    await waitFor(tester, inItem('Milk', food.name));
    expect(await sync.db.entries(workspace()!), hasLength(2));
    await snap(tester, '10-items-offline');
    setOnline(online: true);
    await waitUntil(
      tester,
      () async => (await sync.db.entries(workspace()!)).isEmpty,
      'the queue to replay',
    );
    final replayed = _ok(await itemsRepo.list(tx.id));
    expect(replayed.where((i) => i.name == 'Eggs'), hasLength(1));
    expect(replayed.firstWhere((i) => i.name == 'Milk').categoryId, food.id);
    await snap(tester, '11-items-replayed');
    await back(tester, 'Trans.');
    await waitGone(tester, find.byType(TransactionFormScreen));

    // 4. OEW-151: invite by email in the app; the member joins through a
    // link (the token is the API's, as a mail would carry it).
    const guest = 'm6-guest-$_run@oewang.local';
    await openMore(tester, 'Members');
    await waitFor(tester, inScreen(MembersScreen, find.text(_owner)));
    await tester.tap(find.byTooltip('Invite'));
    await tester.pump(const Duration(milliseconds: 500));
    await dialogText(tester, guest, 'Next');
    await waitFor(tester, find.text('Member'));
    await tester.tap(find.text('Member').last);
    await waitFor(tester, find.text('Invitation sent to $guest.'));
    await snap(tester, '12-invite-sent');
    final res = await container
        .read(apiClientProvider)
        .post(
          '/workspaces/current/invites',
          data: {'email': _member, 'role': 'member'},
        );
    final token = ((res.data as Map)['data'] as Map)['token'] as String;
    await back(tester, 'Settings');
    await logout(tester);

    await login(tester, _member);
    await waitFor(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is Text && (w.data == 'Trans.' || w.data == 'Create workspace'),
      ),
    );
    container.read(appRouterProvider).go('/accept-invite?token=$token');
    await waitUntil(tester, () => workspace() == runWs, 'the member to join');
    await waitFor(tester, find.text('Trans.'));
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(canWriteProvider), isFalse);

    // A viewer sees the items, and cannot change them.
    await waitFor(tester, find.text(note));
    await tester.tap(find.text(note).last);
    await waitFor(tester, find.text('Eggs'));
    for (final n in ['Coffee', 'Bread', 'Milk', 'Eggs']) {
      expect(find.text(n), findsWidgets);
    }
    expect(find.text('Add item'), findsNothing);
    await tester.tap(find.text('Bread').last);
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.byType(GridView),
      findsNothing,
      reason: 'no picker for a viewer',
    );
    await snap(tester, '13-viewer-items');
    await tester.tapAt(const Offset(200, 120)); // the scrim closes the sheet
    await tester.pump(const Duration(seconds: 1));

    await openMore(tester, 'Members');
    await waitFor(tester, inScreen(MembersScreen, find.text(_member)));
    expect(find.byTooltip('Invite'), findsNothing);
    await tester.tap(inScreen(MembersScreen, find.text(_owner)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Change role'), findsNothing);
    await snap(tester, '14-viewer-members');
    await back(tester, 'Settings');
    await logout(tester);

    // The owner changes the member's role, then removes them.
    await login(tester, _owner);
    await waitFor(tester, find.text('Trans.'));
    if (workspace() != runWs) {
      await container.read(sessionControllerProvider.notifier).switchTo(runWs!);
      await waitUntil(tester, () => workspace() == runWs, 'back in the run');
    }
    await openMore(tester, 'Members');
    final memberRow = find.ancestor(
      of: inScreen(MembersScreen, find.text(_member)),
      matching: find.byType(InkWell),
    );
    await waitFor(tester, memberRow);
    await tester.tap(memberRow.first);
    await waitFor(tester, find.text('Change role'));
    await tester.tap(find.text('Change role'));
    await waitFor(tester, find.text('Admin'));
    await tester.tap(find.text('Admin').last);
    await waitFor(
      tester,
      find.descendant(of: memberRow.first, matching: find.text('Admin')),
    );
    final ws2 = container.read(workspacesRepositoryProvider);
    expect(
      _ok(await ws2.members()).firstWhere((m) => m.email == _member).role,
      'admin',
    );
    await snap(tester, '15-member-now-admin');
    await tester.tap(memberRow.first);
    await waitFor(tester, find.text('Remove from workspace'));
    await tester.tap(find.text('Remove from workspace'));
    await waitFor(tester, find.text('Remove member?'));
    await tester.tap(find.text('Remove').last);
    await waitGone(tester, inScreen(MembersScreen, find.text(_member)));
    expect(_ok(await ws2.members()).where((m) => m.email == _member), isEmpty);
    await snap(tester, '16-member-removed');
    await back(tester, 'Settings');

    // 5. OEW-154: the Note tab shows the API's by_note.
    final now = DateTime.now();
    final raw =
        (await container
                    .read(apiClientProvider)
                    .get(
                      '/transactions/summary',
                      queryParameters: {
                        'start_date': _day(DateTime(now.year, now.month)),
                        'end_date': _day(DateTime(now.year, now.month + 1, 0)),
                      },
                    ))
                .data
            as Map;
    final summary = raw['data'] as Map;
    final byNote = [
      for (final r in summary['by_note'] as List)
        if ((r as Map)['type'] == 'expense' && (r['note'] as String).isNotEmpty)
          r,
    ];
    final byWallet = [
      for (final r in summary['by_wallet'] as List)
        if ((r as Map)['type'] == 'expense') r,
    ];
    say('M6INFO by_note expense $byNote');
    say('M6INFO by_wallet expense $byWallet');
    expect(byNote.map((r) => r['note']), contains(note));
    await tab(tester, 'Stats');
    await tester.tap(inScreen(StatsScreen, find.text('Note')).first);
    await tester.pump(const Duration(milliseconds: 600));
    for (final r in byNote) {
      final row = inScreen(StatsScreen, find.text(r['note'] as String));
      await waitFor(tester, row);
      expect(
        find.descendant(
          of: find.ancestor(of: row, matching: find.byType(Row)).first,
          matching: find.text(
            Money.parse(r['total'] as String, currency: 'IDR').format(),
          ),
        ),
        findsOneWidget,
        reason: 'the Note row for ${r['note']} is the API total',
      );
    }
    await snap(tester, '17-stats-note');

    // The real plan's own gate: the scan button shows as the plan says.
    final features = _ok(await ws2.planFeatures());
    say('M6INFO plan features $features');
    await tab(tester, 'Trans');
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.byTooltip('Scan a receipt'),
      features.contains('receipt_scan') ? findsOneWidget : findsNothing,
    );

    // 6. OEW-153: the transaction settings, then a relaunch.
    await openMore(tester, 'Transactions');
    await waitFor(tester, find.byType(TransactionSettingsScreen));
    Future<void> choose(String title) async {
      final row = inScreen(TransactionSettingsScreen, find.text(title));
      await reveal(tester, TransactionSettingsScreen, row);
      await tester.tap(row);
      await tester.pump(const Duration(milliseconds: 500));
    }

    await choose('Monday');
    await choose('Summary');
    await choose('Delete a transaction (writers only)');
    final chosen = container.read(transactionSettingsProvider).valueOrNull!;
    expect(chosen.weeklyStartDay, 'Monday');
    expect(chosen.startScreen, 'Summary');
    expect(chosen.swipeAction, 'Delete');
    await snap(tester, '18-transaction-settings');
    await back(tester, 'Settings');

    await pumpApp(tester, const []);
    container = ProviderScope.containerOf(
      tester.element(find.byType(OewangApp)),
    );
    await waitFor(tester, find.text('Trans.'));
    final kept = container.read(transactionSettingsProvider).valueOrNull;
    expect(kept, isA<TransactionSettings>());
    expect(kept!.weeklyStartDay, 'Monday');
    expect(kept.startScreen, 'Summary');
    expect(kept.swipeAction, 'Delete');

    // Opened on Summary: the per-account card is the API's by_wallet, each
    // in its own currency.
    await waitFor(tester, find.byType(TransactionsSummaryScreen));
    for (final r in byWallet) {
      final label = inScreen(
        TransactionsSummaryScreen,
        find.text('Exp. (${r['wallet_name']})'),
      );
      await waitFor(tester, label);
      expect(
        find.descendant(
          of: find.ancestor(of: label, matching: find.byType(Row)).first,
          matching: find.text(
            Money.parse(
              r['amount'] as String,
              currency: r['currency_code'] as String,
            ).format(),
          ),
        ),
        findsOneWidget,
      );
    }
    await snap(tester, '19-relaunch-summary');
    // The swipe action is Delete: a writer's daily rows can be swiped away.
    await tester.tap(find.text('Daily').first);
    await waitFor(tester, find.text(note));
    expect(
      find.ancestor(of: find.text(note), matching: find.byType(Dismissible)),
      findsOneWidget,
    );

    // Back to the defaults, so a later flow starts as a new install would.
    await container
        .read(transactionSettingsProvider.notifier)
        .set(TransactionSettings.defaults());

    // 7. OEW-140: a plan without the assistant, uploads, receipts and
    // Telegram. The app hides or refuses each.
    await pumpApp(tester, [
      planFeaturesProvider.overrideWith(
        (ref) async => {'statement_import', 'mcp'},
      ),
    ]);
    container = ProviderScope.containerOf(
      tester.element(find.byType(OewangApp)),
    );
    await waitFor(tester, find.text('Trans.'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Scan a receipt'), findsNothing);
    final router = container.read(appRouterProvider);
    unawaited(router.push(AppRoutes.chatNew));
    await waitFor(tester, find.byType(ChatScreen));
    await waitFor(tester, find.text(planRefusal('chat')));
    await snap(tester, '20-plan-chat-refused');
    router.go(AppRoutes.vault);
    await waitFor(tester, find.byType(VaultScreen));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Upload'), findsNothing);
    await snap(tester, '21-plan-vault-no-upload');
    router.go(AppRoutes.telegram);
    await tester.pump(const Duration(seconds: 3));
    final telegramGated = find
        .text(planRefusal('telegram'))
        .evaluate()
        .isNotEmpty;
    say('M6INFO telegram plan refusal shown: $telegramGated');
    await snap(tester, '22-plan-telegram');
  });
}
