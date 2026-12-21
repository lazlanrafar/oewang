import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oewang/components/organisms/chat/chat_view_model.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories_fake/chat_repository_fake.dart';
import 'package:oewang/data/repositories_fake/receipts_repository_fake.dart';
import 'package:oewang/data/repositories_fake/vault_repository_fake.dart';
import 'package:oewang/domain/models/chat.dart';
import 'package:oewang/domain/models/receipt_draft.dart';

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
      expect(vm.readingReceipt, isTrue);
      expect(vm.attachments, isEmpty);
      expect(vm.messages.single.files, ['fake-vault-file-1.jpg']);
    },
  );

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
