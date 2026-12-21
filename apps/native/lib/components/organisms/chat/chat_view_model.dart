import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/data/repositories/chat_repository.dart';
import 'package:oewang/data/repositories/receipts_repository.dart';
import 'package:oewang/data/repositories/vault_repository.dart';
import 'package:oewang/domain/models/chat.dart';
import 'package:oewang/domain/models/chat_turn.dart';
import 'package:oewang/domain/models/vault_file.dart';

/// One conversation: its stored messages and the turn in flight (MOB-8).
///
/// A new conversation has no session until its first message, so opening
/// the chat and leaving makes nothing.
class ChatViewModel extends ChangeNotifier {
  ChatViewModel(
    this._repo, {
    String? sessionId,
    VaultRepository? vault,
    ReceiptsRepository? receipts,
  }) : _sessionId = sessionId,
       _vault = vault,
       _receipts = receipts {
    if (sessionId != null) unawaited(_load(sessionId));
  }

  final ChatRepository _repo;
  final VaultRepository? _vault;
  final ReceiptsRepository? _receipts;

  /// Files uploaded for the next message, through the vault (D23).
  List<VaultFile> attachments = const [];
  bool uploading = false;

  /// Set once files sent with no words were queued for the receipt reader.
  bool readingReceipt = false;
  String? _sessionId;
  StreamSubscription<ChatEvent>? _sub;
  bool _disposed = false;

  String? get sessionId => _sessionId;
  List<ChatMessage> messages = const [];
  ChatTurn turn = const ChatTurn();
  bool loading = false;
  AppError? error;

  bool get canSend => !turn.isActive && !loading && !uploading;

  /// Uploads [file] to the vault and holds it for the next message.
  Future<AppError?> attach(File file) async {
    final vault = _vault;
    if (vault == null || uploading) return null;
    uploading = true;
    _notify();
    final res = await vault.upload(file);
    uploading = false;
    AppError? refused;
    switch (res) {
      case Success(:final value):
        attachments = [...attachments, value];
      case Failure(error: final e):
        refused = e;
    }
    _notify();
    return refused;
  }

  void detach(String id) {
    attachments = [
      for (final f in attachments)
        if (f.id != id) f,
    ];
    _notify();
  }

  /// Reads the conversation again without the loading state, after a saved
  /// card changed: the API re-reads each card's row (OEW-135).
  Future<void> reload() async {
    final id = _sessionId;
    if (id == null || turn.isActive) return;
    if (await _repo.messages(id) case Success(:final value)) {
      messages = value.where((m) => m.role != ChatRole.system).toList();
      _notify();
    }
  }

  Future<void> _load(String id) async {
    loading = true;
    _notify();
    final res = await _repo.messages(id);
    loading = false;
    switch (res) {
      case Success(:final value):
        messages = value.where((m) => m.role != ChatRole.system).toList();
      case Failure(error: final e):
        error = e;
    }
    _notify();
  }

  /// Sends [text] with the held files. Files with no words start no turn:
  /// they are stored, and with [readReceipts] (a writer whose plan reads
  /// receipts) each goes to the receipt reader, which posts the saved table
  /// into this conversation when it is done, as on the web (D131).
  Future<void> send(String text, {bool readReceipts = false}) async {
    final message = text.trim();
    if ((message.isEmpty && attachments.isEmpty) || !canSend) return;
    error = null;

    var id = _sessionId;
    if (id == null) {
      final created = await _repo.createSession();
      switch (created) {
        case Success(:final value):
          id = _sessionId = value.id;
        case Failure(error: final e):
          error = e;
          _notify();
          return;
      }
    }

    final files = attachments;
    attachments = const [];
    final ids = [for (final f in files) f.id];
    if (message.isEmpty) {
      switch (await _repo.sendFiles(id, ids)) {
        case Success(:final value):
          messages = [...messages, value];
          if (readReceipts) {
            for (final fileId in ids) {
              final queued = await _receipts?.queue(
                fileId,
                sessionId: id,
                immediate: true,
              );
              if (queued case Failure(error: final e)) error = e;
            }
            readingReceipt = error == null;
          }
        case Failure(error: final e):
          attachments = files;
          error = e;
      }
      _notify();
      return;
    }

    messages = [
      ...messages,
      ChatMessage(
        id: 'local-${messages.length}',
        role: ChatRole.user,
        content: message,
        files: [for (final f in files) f.name ?? 'File'],
      ),
    ];
    turn = ChatTurn.sending;
    _notify();

    switch (await _repo.send(id, message, attachmentIds: ids)) {
      case Failure(error: final e):
        turn = turn.fail(e.code ?? 'STREAM_FAILED');
        error = e;
        _notify();
      case Success(value: final events):
        _sub = events.listen(
          (e) {
            turn = turn.advance(e.event, e.data);
            if (!turn.isActive) _settle();
            _notify();
          },
          // A dropped connection or an event that fails to open.
          onError: (Object _) {
            turn = turn.fail('STREAM_FAILED');
            _settle();
            _notify();
          },
          // `done` or `error` always arrives last; a stream that just ends
          // lost its tail.
          onDone: () {
            if (turn.isActive) turn = turn.fail('STREAM_FAILED');
            _settle();
            _notify();
          },
        );
    }
  }

  /// Stops generation; the API keeps the partial reply (CHAT-9).
  void stop() {
    if (!turn.isActive) return;
    turn = turn.stop();
    _settle();
    _notify();
  }

  /// The ended turn becomes a message, so it stays when the next one starts.
  void _settle() {
    final sub = _sub;
    _sub = null;
    unawaited(sub?.cancel());
    if (turn.text.isEmpty && turn.toolCalls.isEmpty) return;
    messages = [
      ...messages,
      ChatMessage(
        id: turn.messageId ?? 'local-${messages.length}',
        role: ChatRole.assistant,
        content: turn.text,
        toolCalls: turn.toolCalls,
      ),
    ];
    turn = ChatTurn(status: turn.status, errorCode: turn.errorCode);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
