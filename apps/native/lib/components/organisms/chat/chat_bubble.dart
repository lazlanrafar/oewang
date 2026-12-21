import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_radius.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// A rounded bubble for one side of the conversation. The assistant's side
/// is Markdown (lists, bold, headings, tables); the text it is given has
/// already lost its links ([displayText]), no link is made tappable and no
/// image is fetched, so nothing in the model's text acts (ai-safety.md).
/// [files] lists the names of what a user message carried.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    required this.text,
    required this.fromUser,
    this.files = const [],
    super.key,
  });

  final String text;
  final bool fromUser;
  final List<String> files;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = OewangFonts.sans(
      color: palette.foreground,
      fontSize: OewangFonts.callout,
      height: 1.4,
    );
    if (!fromUser) {
      return SelectionArea(
        child: MarkdownBody(
          data: text,
          styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
            p: style,
            listBullet: style,
            // An autolinked bare URL reads as the words around it.
            a: style,
            tableBody: style,
            tableHead: style.copyWith(fontWeight: FontWeight.w600),
          ),
          imageBuilder: (_, _, alt) => Text(alt ?? '', style: style),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: OewangSpacing.md,
          vertical: OewangSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: palette.muted,
          borderRadius: BorderRadius.circular(OewangRadius.xl),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final name in files)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.paperclip,
                    size: 14,
                    color: palette.mutedForeground,
                  ),
                  const SizedBox(width: OewangSpacing.xs),
                  Flexible(
                    child: Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(color: palette.mutedForeground),
                    ),
                  ),
                ],
              ),
            if (text.isNotEmpty) SelectableText(text, style: style),
          ],
        ),
      ),
    );
  }
}
