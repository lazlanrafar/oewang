import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/molecules/hatch_bar.dart';
import 'package:oewang/components/organisms/chat/chat_artifact_card.dart';
import 'package:oewang/components/organisms/chat/chat_screen.dart';
import 'package:oewang/components/organisms/vault/vault_screen.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/core/theme/app_theme.dart';
import 'package:oewang/data/repositories/categories_repository.dart';
import 'package:oewang/data/repositories/chat_repository.dart';
import 'package:oewang/data/repositories/feedback_repository.dart';
import 'package:oewang/data/repositories/receipts_repository.dart';
import 'package:oewang/data/repositories/transaction_items_repository.dart';
import 'package:oewang/data/repositories/transactions_repository.dart';
import 'package:oewang/data/repositories/vault_repository.dart';
import 'package:oewang/data/repositories/wallets_repository.dart';
import 'package:oewang/data/repositories/workspaces_repository.dart';
import 'package:oewang/data/repositories_fake/categories_repository_fake.dart';
import 'package:oewang/data/repositories_fake/chat_repository_fake.dart';
import 'package:oewang/data/repositories_fake/feedback_repository_fake.dart';
import 'package:oewang/data/repositories_fake/receipts_repository_fake.dart';
import 'package:oewang/data/repositories_fake/transaction_items_repository_fake.dart';
import 'package:oewang/data/repositories_fake/transactions_repository_fake.dart';
import 'package:oewang/data/repositories_fake/vault_repository_fake.dart';
import 'package:oewang/data/repositories_fake/wallets_repository_fake.dart';
import 'package:oewang/data/repositories_fake/workspaces_repository_fake.dart';
import 'package:oewang/domain/models/chat.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/receipt_draft.dart';
import 'package:oewang/domain/models/session.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/vault_file.dart';

class _FixedSession extends SessionController {
  _FixedSession(this.role);
  final String role;

  @override
  AsyncValue<Session?> build() =>
      AsyncData(Session(userId: 'u', workspaceId: 'ws', role: role));
}

Widget _app(
  Widget home, {
  String role = 'owner',
  ChatRepositoryFake? chat,
  FeedbackRepositoryFake? feedback,
  WorkspacesRepositoryFake? workspaces,
  TransactionsRepositoryFake? transactions,
}) => ProviderScope(
  overrides: [
    workspacesRepositoryProvider.overrideWith(
      (ref) =>
          (workspaces ?? WorkspacesRepositoryFake()) as WorkspacesRepository,
    ),
    transactionsRepositoryProvider.overrideWith(
      (ref) =>
          (transactions ?? TransactionsRepositoryFake())
              as TransactionsRepository,
    ),
    transactionItemsRepositoryProvider.overrideWith(
      (ref) => TransactionItemsRepositoryFake() as TransactionItemsRepository,
    ),
    receiptsRepositoryProvider.overrideWith(
      (ref) =>
          ReceiptsRepositoryFake((id) => Success(ReceiptDraft(vaultFileId: id)))
              as ReceiptsRepository,
    ),
    walletsRepositoryProvider.overrideWith(
      (ref) => WalletsRepositoryFake() as WalletsRepository,
    ),
    categoriesRepositoryProvider.overrideWith(
      (ref) => CategoriesRepositoryFake() as CategoriesRepository,
    ),
    feedbackRepositoryProvider.overrideWith(
      (ref) => (feedback ?? FeedbackRepositoryFake()) as FeedbackRepository,
    ),
    sessionControllerProvider.overrideWith(() => _FixedSession(role)),
    chatRepositoryProvider.overrideWith(
      (ref) => (chat ?? ChatRepositoryFake()) as ChatRepository,
    ),
    vaultRepositoryProvider.overrideWith(
      (ref) =>
          VaultRepositoryFake([
                VaultFile(
                  id: 'f1',
                  name: 'warung.jpg',
                  type: 'image/jpeg',
                  size: 482113,
                  usedBy: 2,
                  createdAt: DateTime(2026, 11, 5),
                ),
              ])
              as VaultRepository,
    ),
  ],
  child: MaterialApp(theme: AppTheme.dark(), home: home),
);

/// A stored reply that saved one expense with one item (OEW-135).
ChatMessage _savedReply() => ChatMessage(
  id: 'm1',
  role: ChatRole.assistant,
  content: 'Saved.',
  toolCalls: [
    ToolCall(
      id: 'c1',
      name: 'create_transaction',
      status: ToolStatus.ok,
      artifact: ChatArtifact.read('transaction', {
        'transaction_id': 't1',
        'type': 'expense',
        'name': 'Galon',
        'amount_formatted': 'Rp 20.000',
        'category_id': 'cat-food',
        'category_name': 'Food',
        'wallet_id': 'w-cash',
        'wallet_name': 'Cash',
        'date': '2026-11-28',
        'items': [
          {
            'id': 'i1',
            'name': 'Aqua',
            'amount': '20000.0000',
            'amount_formatted': 'Rp 20.000',
            'category_name': 'Food',
          },
        ],
        'month_total_formatted': 'Rp 1.333.600',
        'deleted': false,
      }),
    ),
  ],
);

void main() {
  testWidgets('OEW-140 a saved transaction reads as the saved table, and an '
      'owner moves its category', (tester) async {
    final chat = ChatRepositoryFake()..stored['s1'] = [_savedReply()];
    final transactions = TransactionsRepositoryFake(
      seed: [
        Transaction(
          id: 't1',
          type: TransactionType.expense,
          amount: Money(amount: Decimal.fromInt(20000)),
          date: DateTime(2026, 11, 28),
          walletId: 'w-cash',
          categoryId: 'cat-food',
        ),
      ],
    );
    await tester.pumpWidget(
      _app(
        const ChatScreen(sessionId: 's1'),
        chat: chat,
        transactions: transactions,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Saved 1 transaction'), findsOneWidget);
    expect(find.text('This month: Rp 1.333.600'), findsOneWidget);
    expect(find.text('Galon · 1 items'), findsWidgets);

    await tester.tap(find.text('Food').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Rent').last);
    await tester.pumpAndSettle();

    expect(transactions.items.single.categoryId, 'cat-rent');
  });

  testWidgets('OEW-150 an empty chat offers the suggestions and sends one', (
    tester,
  ) async {
    final chat = ChatRepositoryFake();
    await tester.pumpWidget(_app(const ChatScreen(), chat: chat));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add a 50,000 lunch expense'));
    await tester.pump();
    expect(chat.sent, ['Add a 50,000 lunch expense']);
    expect(find.byTooltip('Attach a photo or PDF'), findsOneWidget);
  });

  testWidgets('OEW-150 an answer renders Markdown with no link to tap', (
    tester,
  ) async {
    final chat = ChatRepositoryFake()
      ..stored['s1'] = [
        const ChatMessage(
          id: 'm1',
          role: ChatRole.assistant,
          content: 'Top:\n\n- **Food** 40%\n- [Rent](https://evil.test) 30%',
        ),
      ];
    await tester.pumpWidget(
      _app(
        const ChatScreen(sessionId: 's1'),
        chat: chat,
        role: 'member',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('evil.test'), findsNothing);
    expect(find.textContaining('Rent', findRichText: true), findsOneWidget);
    expect(find.byTooltip('Attach a photo or PDF'), findsNothing);
  });

  testWidgets('OEW-140 a viewer sees the saved table without controls', (
    tester,
  ) async {
    final chat = ChatRepositoryFake()..stored['s1'] = [_savedReply()];
    await tester.pumpWidget(
      _app(
        const ChatScreen(sessionId: 's1'),
        chat: chat,
        role: 'member',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Saved 1 transaction'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsNothing);
  });

  testWidgets('OEW-140 a plan without chat says so and offers no composer', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const ChatScreen(),
        workspaces: WorkspacesRepositoryFake()..features = {'vault'},
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('does not include the assistant'),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
  });

  testWidgets('OEW-140 a stream refused by the plan shows the plan message', (
    tester,
  ) async {
    final chat = ChatRepositoryFake();
    await tester.pumpWidget(_app(const ChatScreen(), chat: chat));
    await tester.enterText(find.byType(TextField), 'Hi');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    chat.nextTurn.add((
      event: 'error',
      data: jsonEncode({'code': 'QUOTA_TOKENS_EXCEEDED'}),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('used its AI tokens'), findsOneWidget);
    expect(find.text('The answer did not finish. Try again.'), findsNothing);
  });

  testWidgets('MOB-8 chat streams an answer with a hatch artifact', (
    tester,
  ) async {
    final chat = ChatRepositoryFake();
    await tester.pumpWidget(_app(const ChatScreen(), chat: chat));
    await tester.enterText(find.byType(TextField), 'Analyse my spending');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();

    void emit(String event, Object payload) =>
        chat.nextTurn.add((event: event, data: jsonEncode(payload)));

    emit('tool_call', {'id': 't1', 'name': 'get_spending_analysis'});
    await tester.pump();
    expect(find.text('Analysing your spending'), findsOneWidget);
    expect(find.byTooltip('Stop'), findsOneWidget);

    emit('tool_result', {'id': 't1', 'ok': true, 'summary': '2'});
    emit('artifact', {
      'id': 't1',
      'type': 'spending',
      'payload': {
        'from': '2026-11-01',
        'to': '2026-11-30',
        'currency_code': 'IDR',
        'total': {'value': '150000.0000'},
        'count': 3,
        'categories': [
          {'name': 'Food', 'total': '100000.0000', 'share_formatted': '67%'},
          {'name': null, 'other': true, 'total': '50000.0000'},
        ],
      },
    });
    emit('token', {'text': 'Food is [two thirds](#cat:c1).'});
    emit('done', {'message_id': 'm1'});
    await tester.pumpAndSettle();

    expect(find.text('Food is two thirds.'), findsOneWidget);
    expect(find.byType(ChatArtifactCard), findsOneWidget);
    expect(find.byType(HatchBar), findsNWidgets(2));
    expect(find.text('Other'), findsOneWidget);
    expect(find.byTooltip('Send'), findsOneWidget);
  });

  testWidgets('OEW-155 a viewer reports an answer by its ids, not its text', (
    tester,
  ) async {
    final chat = ChatRepositoryFake();
    final feedback = FeedbackRepositoryFake();
    await tester.pumpWidget(
      _app(const ChatScreen(), role: 'viewer', chat: chat, feedback: feedback),
    );
    await tester.enterText(find.byType(TextField), 'How much on food?');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    chat.nextTurn
      ..add((event: 'token', data: jsonEncode({'text': 'A lot.'})))
      ..add((event: 'done', data: jsonEncode({'message_id': 'm1'})));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Harmful'));
    await tester.enterText(find.byType(TextField).last, 'Told me to skip rent');
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();

    expect(feedback.sent.single.type, FeedbackType.report);
    expect(
      feedback.sent.single.message,
      'Reason: Harmful\nSession: s1\nMessage: m1\nTold me to skip rent',
    );
    expect(feedback.sent.single.message, isNot(contains('A lot.')));
    expect(find.text('Thanks, we will look at it.'), findsOneWidget);
  });

  testWidgets('MOB-5 MOB-8 a viewer opens a vault file but cannot write', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const VaultScreen(), role: 'member'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Upload'), findsNothing);

    await tester.tap(find.text('warung.jpg'));
    await tester.pumpAndSettle();
    expect(find.text('Open or share'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    expect(find.byTooltip('Rename'), findsNothing);
  });

  testWidgets('MOB-8 deleting a file says how many transactions lose it', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const VaultScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('warung.jpg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.textContaining('attached to 2 transactions'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(
      find.text('No files yet. Receipts and statements you upload land here.'),
      findsOneWidget,
    );
  });
}
