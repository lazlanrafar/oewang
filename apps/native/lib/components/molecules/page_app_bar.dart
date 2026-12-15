import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// Standard screen header: centered title + a `‹ backLabel` leading button.
///
/// Title color follows the theme — passing `OewangFonts.sans(fontSize: OewangFonts.title)`
/// directly rendered white in light mode because that helper defaults to the
/// dark foreground. `surfaceTintColor: transparent` also kills M3's grey
/// scrolled-under tint.
class PageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const PageAppBar({
    required this.title,
    this.backLabel = 'Back',
    this.actions,
    super.key,
  });

  final String title;
  final String backLabel;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // A root screen (Create workspace after sign-up) has nothing to go back
    // to, so it gets no back button rather than one that does nothing.
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    return AppBar(
      automaticallyImplyLeading: false,
      surfaceTintColor: Colors.transparent,
      // Money Manager's back: the chevron near the screen's edge and the
      // label beside it, with iOS's fade on press. A Material IconButton
      // centred this in the leading slot, leaving a gap on the left.
      leading: !canPop
          ? null
          : Semantics(
              button: true,
              label: backLabel,
              excludeSemantics: true,
              child: CupertinoButton(
                padding: const EdgeInsets.only(left: 8, right: 8),
                minimumSize: const Size(44, 44),
                alignment: Alignment.centerLeft,
                onPressed: () => Navigator.of(context).maybePop(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.chevron_left,
                      size: 26,
                      color: palette.foreground,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        backLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OewangFonts.sans(
                          color: palette.foreground,
                          fontSize: OewangFonts.callout,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      leadingWidth: canPop ? 130 : null,
      title: Text(
        title,
        style: OewangFonts.sans(
          color: palette.foreground,
          fontSize: OewangFonts.title,
          fontWeight: FontWeight.w600,
        ),
      ),
      actions: actions,
    );
  }
}
