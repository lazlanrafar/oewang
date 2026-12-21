import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/organisms/chat/chat_artifact_card.dart';
import 'package:oewang/components/organisms/chat/chat_bubble.dart';
import 'package:oewang/components/organisms/chat/chat_report_sheet.dart';
import 'package:oewang/components/organisms/chat/chat_tool_line.dart';
import 'package:oewang/components/organisms/chat/chat_transaction_table.dart';
import 'package:oewang/components/organisms/chat/chat_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_radius.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/data/repositories_remote/dio_error_mapper.dart';
import 'package:oewang/domain/models/chat.dart';
import 'package:oewang/domain/models/chat_turn.dart';
import 'package:oewang/domain/models/receipt_job.dart';

final chatVmProvider = ChangeNotifierProvider.autoDispose
    .family<ChatViewModel, String?>(
      (ref, id) => ChatViewModel(
        ref.watch(chatRepositoryProvider),
        sessionId: id,
        vault: ref.watch(vaultRepositoryProvider),
        receipts: ref.watch(receiptsRepositoryProvider),
      ),
    );

/// The three questions an empty conversation offers, the web's own
/// (`chat-suggestions.svelte`): one read, one write and one summary.
const chatSuggestions = [
  'How much did I spend on food last month?',
  'Add a 50,000 lunch expense',
  'What is my biggest expense this month?',
];

/// One conversation (`/chat/:id`, or `/chat/new` before the first message).
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({this.sessionId, super.key});

  final String? sessionId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send(ChatViewModel vm, [String? suggestion]) {
    final text = suggestion ?? _input.text;
    if (text.trim().isEmpty && vm.attachments.isEmpty) return;
    if (suggestion == null) _input.clear();
    vm.send(
      text,
      readReceipts:
          ref.read(canWriteProvider) &&
          ref.read(planAllowsProvider('receipt_scan')),
    );
  }

  Future<void> _attach(ChatViewModel vm) async {
    final source = await showModalBottomSheet<_Source>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListRow(
              icon: CupertinoIcons.camera,
              title: 'Take photo',
              onTap: () => Navigator.of(ctx).pop(_Source.camera),
            ),
            ListRow(
              icon: CupertinoIcons.photo_on_rectangle,
              title: 'Choose from gallery',
              onTap: () => Navigator.of(ctx).pop(_Source.gallery),
            ),
            ListRow(
              icon: CupertinoIcons.doc,
              title: 'Choose a PDF',
              onTap: () => Navigator.of(ctx).pop(_Source.pdf),
            ),
          ],
        ),
      ),
    );
    final path = switch (source) {
      null => null,
      _Source.pdf => await _pickPdf(),
      // The receipt scan's size: near 1 MB, well inside the vault's 10 MB.
      _ => (await ImagePicker().pickImage(
        source: source == _Source.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 85,
      ))?.path,
    };
    if (path == null || !mounted) return;
    final error = await vm.attach(File(path));
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  /// A PDF (a statement, an invoice) goes to the vault like a photo, as the
  /// web's composer takes one (`application/pdf`).
  static Future<String?> _pickPdf() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (picked == null) return null;
    if (picked.path case final path?) return path;
    // A picker that answers a content URI has no file on disk: copy it out.
    final copy = File('${Directory.systemTemp.path}/${picked.name}');
    await copy.writeAsBytes(await picked.xFile.readAsBytes());
    return copy.path;
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(chatVmProvider(widget.sessionId));
    final palette = context.palette;
    final turn = vm.turn;
    final muted = OewangFonts.sans(
      color: palette.mutedForeground,
      fontSize: OewangFonts.footnote,
    );

    // Newest at the bottom: the list is reversed so it stays pinned there
    // while tokens arrive.
    final canEdit = ref.watch(canWriteProvider);
    // Known to be outside the plan: say so instead of offering the composer
    // (D128). Unknown (offline) leaves it open; the API refuses then.
    final allowed = ref.watch(planAllowsProvider('chat'));
    final items = <Widget>[
      if (turn.isActive) _LiveTurn(turn: turn),
      if (turn.status == TurnStatus.failed)
        // A refusal before the stream already carries its plain words.
        Text(vm.error?.message ?? _failure(turn.errorCode), style: muted),
      if (turn.status == TurnStatus.stopped) Text('Stopped.', style: muted),
      if (vm.receiptNote case final job?) _ReceiptNote(job: job),
      for (final m in vm.messages.reversed)
        _Message(
          message: m,
          sessionId: vm.sessionId,
          canEdit: canEdit,
          onChanged: vm.reload,
        ),
    ];

    return Scaffold(
      appBar: const PageAppBar(title: 'Chat'),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: vm.loading
                  ? const Center(child: CircularProgressIndicator.adaptive())
                  : vm.messages.isEmpty && !turn.isActive
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(OewangSpacing.lg),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              vm.error?.message ??
                                  (allowed
                                      ? 'Ask about your money: spending, '
                                            'budgets, a transaction to add.'
                                      : planRefusal('chat')),
                              style: muted,
                              textAlign: TextAlign.center,
                            ),
                            if (allowed) ...[
                              const SizedBox(height: OewangSpacing.lg),
                              for (final s in chatSuggestions)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: OewangSpacing.sm,
                                  ),
                                  child: Button(
                                    label: s,
                                    variant: ButtonVariant.outlined,
                                    onPressed: vm.canSend
                                        ? () => _send(vm, s)
                                        : null,
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      reverse: true,
                      padding: const EdgeInsets.all(OewangSpacing.lg),
                      itemCount: items.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: OewangSpacing.lg),
                      itemBuilder: (_, i) => items[i],
                    ),
            ),
            Divider(height: 1, color: palette.border),
            if (vm.attachments.isNotEmpty || vm.uploading)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OewangSpacing.sm,
                  OewangSpacing.sm,
                  OewangSpacing.sm,
                  0,
                ),
                child: Wrap(
                  spacing: OewangSpacing.sm,
                  children: [
                    for (final f in vm.attachments)
                      InputChip(
                        avatar: const Icon(CupertinoIcons.paperclip, size: 16),
                        label: Text(f.name ?? 'File'),
                        onDeleted: () => vm.detach(f.id),
                        deleteButtonTooltipMessage: 'Remove',
                      ),
                    if (vm.uploading)
                      const Padding(
                        padding: EdgeInsets.all(OewangSpacing.sm),
                        child: CircularProgressIndicator.adaptive(),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(OewangSpacing.sm),
              child: Row(
                children: [
                  // Attaching uploads to the vault and reads a receipt: a
                  // writer's, and the plan's `vault` and `receipt_scan`, as
                  // the web's composer gates it (D23, D128).
                  if (allowed &&
                      canEdit &&
                      ref.watch(planAllowsProvider('vault')) &&
                      ref.watch(planAllowsProvider('receipt_scan')))
                    IconButton(
                      tooltip: 'Attach a photo or PDF',
                      onPressed: turn.isActive || vm.uploading
                          ? null
                          : () => _attach(vm),
                      icon: const Icon(CupertinoIcons.paperclip),
                    ),
                  Expanded(
                    child: TextField(
                      enabled: allowed,
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(vm),
                      decoration: const InputDecoration(
                        hintText: 'Ask anything',
                      ),
                    ),
                  ),
                  if (turn.isActive)
                    IconButton(
                      tooltip: 'Stop',
                      onPressed: vm.stop,
                      icon: const Icon(CupertinoIcons.stop_circle),
                    )
                  else
                    IconButton(
                      tooltip: 'Send',
                      onPressed: vm.canSend && allowed ? () => _send(vm) : null,
                      icon: const Icon(CupertinoIcons.arrow_up),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _failure(String? code) =>
      messageForCode(code, const {'feature': 'chat'}) ??
      switch (code) {
        'AI_UNAVAILABLE' =>
          'The assistant is unavailable right now. Try again.',
        'RATE_LIMITED' => 'Too many messages. Wait a moment and try again.',
        _ => 'The answer did not finish. Try again.',
      };
}

class _Message extends StatelessWidget {
  const _Message({
    required this.message,
    this.sessionId,
    this.canEdit = false,
    this.onChanged,
  });

  final ChatMessage message;
  final String? sessionId;
  final bool canEdit;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    if (message.role == ChatRole.user) {
      return ChatBubble(
        text: message.content,
        fromUser: true,
        files: message.files,
      );
    }
    final session = sessionId;
    // A stopped or failed turn has no stored id until the session reloads.
    final stored = !message.id.startsWith('local-');
    return _Answer(
      text: message.content,
      calls: message.toolCalls,
      canEdit: canEdit,
      onChanged: onChanged,
      onReport: session == null || !stored
          ? null
          : () => showChatReportSheet(
              context,
              sessionId: session,
              messageId: message.id,
            ),
    );
  }
}

class _LiveTurn extends StatelessWidget {
  const _LiveTurn({required this.turn});

  final ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    final phase = turn.phase;
    return _Answer(text: turn.visibleText, calls: turn.toolCalls, phase: phase);
  }
}

/// The assistant's side: tools first, then the words, then any analysis.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.text,
    required this.calls,
    this.phase,
    this.onReport,
    this.canEdit = false,
    this.onChanged,
  });

  final String text;
  final List<ToolCall> calls;
  final String? phase;
  final VoidCallback? onReport;

  /// A writer, on a finished reply: the saved table's controls (OEW-135).
  final bool canEdit;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // Every row the reply saved reads as one table (OEW-135).
    final saved = [
      for (final c in calls)
        if (c.artifact?.kind == 'transaction') c.artifact!.payload,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChatToolLine(calls: calls),
        if (phase != null)
          Text(
            '$phase…',
            style: OewangFonts.sans(
              color: palette.mutedForeground,
              fontSize: OewangFonts.footnote,
            ),
          ),
        if (text.isNotEmpty)
          ChatBubble(text: displayText(text), fromUser: false),
        for (final call in calls)
          if (call.artifact != null && call.artifact!.kind != 'transaction')
            ChatArtifactCard(artifact: call.artifact!),
        if (saved.isNotEmpty)
          ChatTransactionTable(
            cards: saved,
            canEdit: canEdit,
            onChanged: onChanged,
          ),
        if (onReport != null)
          IconButton(
            tooltip: 'Report',
            onPressed: onReport,
            icon: Icon(CupertinoIcons.flag, color: palette.mutedForeground),
          ),
      ],
    );
  }
}

enum _Source { camera, gallery, pdf }

/// The conversation's side of a receipt the queue reads (D131), in the
/// web's words (`chat-receipt-status.svelte`). A saved receipt shows as its
/// table instead.
class _ReceiptNote extends StatelessWidget {
  const _ReceiptNote({required this.job});

  final ReceiptJob job;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final failed = !job.isActive;
    final text = failed
        ? messageForCode(job.code) ??
              switch (job.code) {
                'RECEIPT_UNREADABLE' =>
                  'That image could not be read as a receipt.',
                'EXTRACTION_NO_ANSWER' =>
                  "The receipt reader didn't answer in time, so this file "
                      "wasn't read. Attach it again in a moment, or enter it "
                      'by hand.',
                _ =>
                  "I couldn't save this receipt. Enter it by hand from "
                      'Transactions.',
              }
        : job.code != null
        ? 'The reader is busy. Your receipt is kept and will be saved '
              "automatically; I'll show it here."
        : 'Reading and saving the receipt. A long one can take a minute.';
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          if (!failed) ...[
            SizedBox.square(
              dimension: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: palette.mutedForeground,
              ),
            ),
            const SizedBox(width: OewangSpacing.sm),
          ],
          Expanded(
            child: Text(
              text,
              style: OewangFonts.sans(
                color: failed
                    ? Theme.of(context).colorScheme.error
                    : palette.mutedForeground,
                fontSize: OewangFonts.footnote,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
