import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/molecules/segmented_tabs.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/data/repositories/feedback_repository.dart';

/// Reports one assistant answer as feedback of type `report`. It sends the
/// ids only, never the answer text, and writes nothing to the workspace, so
/// every role may report.
Future<void> showChatReportSheet(
  BuildContext context, {
  required String sessionId,
  required String messageId,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        _ChatReportSheet(sessionId: sessionId, messageId: messageId),
  );
  if (sent != true || !context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('Thanks, we will look at it.')));
}

class _ChatReportSheet extends ConsumerStatefulWidget {
  const _ChatReportSheet({required this.sessionId, required this.messageId});

  final String sessionId;
  final String messageId;

  @override
  ConsumerState<_ChatReportSheet> createState() => _ChatReportSheetState();
}

class _ChatReportSheetState extends ConsumerState<_ChatReportSheet> {
  static const _reasons = ['Offensive', 'Harmful', 'Wrong', 'Other'];

  String _reason = _reasons.first;
  String _details = '';
  bool _sending = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final details = _details.trim();
    final res = await ref
        .read(feedbackRepositoryProvider)
        .submit(
          type: FeedbackType.report,
          message: [
            'Reason: $_reason',
            'Session: ${widget.sessionId}',
            'Message: ${widget.messageId}',
            if (details.isNotEmpty) details,
          ].join('\n'),
        );
    if (!mounted) return;
    switch (res) {
      case Success():
        Navigator.of(context).pop(true);
      case Failure(error: final e):
        setState(() {
          _sending = false;
          _error = e.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(
                'Report this answer',
                style: OewangFonts.sans(
                  color: context.palette.foreground,
                  fontSize: OewangFonts.title,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            OewangSegmentedTabs<String>(
              selected: _reason,
              onChanged: (r) => setState(() => _reason = r),
              segments: [
                for (final r in _reasons) SegmentItem(value: r, label: r),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Input(
                variant: InputVariant.underline,
                hintText: 'What was wrong with it? (optional)',
                maxLines: 4,
                minLines: 2,
                onChanged: (v) => _details = v,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: OewangFonts.sans(color: OewangColors.coral),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Button(
                label: 'Send report',
                loading: _sending,
                onPressed: _sending ? null : _send,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
