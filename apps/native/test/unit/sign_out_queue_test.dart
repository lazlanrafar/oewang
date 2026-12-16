import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/data/repositories_fake/auth_repository_fake.dart';
import 'package:oewang/data/repositories_fake/device_tokens_repository_fake.dart';
import 'package:oewang/data/repositories_fake/workspaces_repository_fake.dart';
import 'package:oewang/data/services/db/app_database.dart';
import 'package:oewang/data/services/push/push_messaging.dart';
import 'package:oewang/data/services/storage/preferences_service.dart';
import 'package:oewang/domain/models/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await PreferencesService.open();
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(AuthRepositoryFake()),
        workspacesRepositoryProvider.overrideWithValue(
          WorkspacesRepositoryFake(),
        ),
        deviceTokensRepositoryProvider.overrideWithValue(
          DeviceTokensRepositoryFake([]),
        ),
        pushMessagingProvider.overrideWithValue(_NoPush()),
        preferencesServiceProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('MOB-6: a refused refresh keeps the write queue for its owner; '
      "another user's sign-in drops it", () async {
    final session = container.read(sessionControllerProvider.notifier);
    await session.enter(const Session(userId: 'u1', workspaceId: 'ws-1'));
    await db.enqueue(
      const QueueEntry(
        workspaceId: 'ws-1',
        kind: 'categories',
        op: QueueOp.create,
        entityId: 'c1',
        payload: {'id': 'c1', 'name': 'Food'},
      ),
    );
    await db.putRow('ws-1', 'categories', {'id': 'c1', 'name': 'Food'});

    session.signedOut();
    await pumpEventQueue();
    expect(await db.unsentCount(), 1);
    expect(await db.rows('ws-1', 'categories'), isEmpty);

    await session.enter(const Session(userId: 'u1', workspaceId: 'ws-1'));
    expect(await db.unsentCount(), 1);

    session.signedOut();
    await session.enter(const Session(userId: 'u2', workspaceId: 'ws-1'));
    expect(await db.unsentCount(), 0);
  });

  test('MOB-6: the first launch after the update keeps the queue', () async {
    await db.enqueue(
      const QueueEntry(
        workspaceId: 'ws-1',
        kind: 'categories',
        op: QueueOp.create,
        entityId: 'c1',
        payload: {'id': 'c1', 'name': 'Food'},
      ),
    );

    await container
        .read(sessionControllerProvider.notifier)
        .enter(const Session(userId: 'u1', workspaceId: 'ws-1'));

    expect(await db.unsentCount(), 1);
  });
}
