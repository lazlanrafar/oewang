import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/chat/chat_view_model.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories_fake/chat_repository_fake.dart';
import 'package:oewang/data/repositories_fake/receipts_repository_fake.dart';
import 'package:oewang/data/repositories_fake/vault_repository_fake.dart';
import 'package:oewang/domain/models/chat.dart';
import 'package:oewang/domain/models/receipt_draft.dart';
import 'package:oewang/domain/models/receipt_job.dart';

void main() {
  late ChatRepositoryFake chat;
  late ReceiptsRepositoryFake receipts;
  late ChatViewModel vm;

  setUp(() {
    chat = ChatRepositoryFake();
    receipts = ReceiptsRepositoryFake(
      (id) => Success(ReceiptDraft(vaultFileId: id)),
    );
    vm = ChatViewModel(chat, vault: VaultRepositoryFake(), receipts: receipts);
  });

  tearDown(() => vm.dispose());

  test(
    'OEW-150 a photo with no words is stored and read as a receipt',
    () async {
      await vm.attach(File('/tmp/receipt.jpg'));
      expect(vm.attachments.single.name, 'receipt.jpg');

      await vm.send('  ', readReceipts: true);

      expect(chat.sentFiles, ['fake-vault-file-1']);
      expect(chat.sent, isEmpty, reason: 'files alone start no turn');
      expect(receipts.queued, ['fake-vault-file-1']);
      expect(vm.receiptNote?.vaultFileId, 'fake-vault-file-1');
      expect(vm.watchingReceipts, isTrue);
      expect(vm.attachments, isEmpty);
      expect(vm.messages.single.files, ['fake-vault-file-1.jpg']);
    },
  );

  group('OEW-156 a receipt sent with no words', () {
    const file = 'fake-vault-file-1';

    setUp(() async {
      await vm.attach(File('/tmp/receipt.jpg'));
      await vm.send('', readReceipts: true);
    });

    test('shows the job while it runs, then the saved table, and stops '
        'asking', () async {
      receipts.jobRows[file] = const ReceiptJob(
        id: 'job-1',
        vaultFileId: file,
        status: 'processing',
      );
      await vm.pollReceipts();
      expect(vm.receiptNote?.status, 'processing');
      expect(vm.watchingReceipts, isTrue);
      expect(receipts.seen, isEmpty);

      // The reader saved it and posted its table into the conversation.
      chat.stored[vm.sessionId!] = [
        const ChatMessage(id: 'm1', role: ChatRole.user, content: ''),
        const ChatMessage(id: 'm2', role: ChatRole.assistant, content: 'Saved'),
      ];
      receipts.jobRows[file] = const ReceiptJob(
        id: 'job-1',
        vaultFileId: file,
        status: 'done',
        transactionId: 'tx-1',
      );
      await vm.pollReceipts();
      expect(vm.receiptNote, isNull);
      expect(vm.messages.map((m) => m.id), ['m1', 'm2']);
      expect(receipts.seen, ['job-1']);
      expect(vm.watchingReceipts, isFalse);
    });

    test('a busy reader is a queued note; a failure keeps its code and '
        'ends the watch', () async {
      receipts.jobRows[file] = const ReceiptJob(
        id: 'job-1',
        vaultFileId: file,
        code: 'AI_UNAVAILABLE',
      );
      await vm.pollReceipts();
      expect(vm.receiptNote?.isActive, isTrue);
      expect(vm.receiptNote?.code, 'AI_UNAVAILABLE');

      receipts.jobRows[file] = const ReceiptJob(
        id: 'job-1',
        vaultFileId: file,
        status: 'failed',
        code: 'RECEIPT_UNREADABLE',
      );
      await vm.pollReceipts();
      expect(vm.receiptNote?.status, 'failed');
      expect(vm.receiptNote?.code, 'RECEIPT_UNREADABLE');
      expect(receipts.seen, ['job-1']);
      expect(vm.watchingReceipts, isFalse);
    });

    test('a look that gets no answer keeps watching', () async {
      await vm.pollReceipts(); // no row for the file yet
      expect(vm.receiptNote?.isActive, isTrue);
      expect(vm.watchingReceipts, isTrue);
    });
  });

  test('OEW-156 leaving the chat stops the watch', () async {
    final other = ChatViewModel(
      ChatRepositoryFake(),
      vault: VaultRepositoryFake(),
      receipts: receipts,
    );
    await other.attach(File('/tmp/receipt.jpg'));
    await other.send('', readReceipts: true);
    expect(other.watchingReceipts, isTrue);
    other.dispose();
    expect(other.watchingReceipts, isFalse);
  });

  test('OEW-156 without the receipt reader nothing is watched', () async {
    await vm.attach(File('/tmp/statement.pdf'));
    await vm.send('');
    expect(receipts.queued, isEmpty);
    expect(vm.receiptNote, isNull);
    expect(vm.watchingReceipts, isFalse);
  });

  test('OEW-150 words with a photo carry its id into the turn', () async {
    await vm.attach(File('/tmp/receipt.jpg'));
    await vm.send('What is this?');

    expect(chat.sent, ['What is this?']);
    expect(chat.sentFiles, ['fake-vault-file-1']);
    expect(receipts.queued, isEmpty);
    expect(vm.messages.single.files, ['receipt.jpg']);
  });

  test('OEW-150 links and images in model text become their label', () {
    expect(
      displayText(
        '**Food** is [two thirds](#cat:c1), see [this](https://evil.test) '
        'and ![x](https://evil.test/p.png) <https://evil.test>',
      ),
      '**Food** is two thirds, see this and x https://evil.test',
    );
  });
}
