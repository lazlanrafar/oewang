import 'package:flutter/material.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';

/// One section of a [StickySectionList]: a header of a fixed height and the
/// rows under it.
typedef StickySection = ({
  Widget header,
  double headerHeight,
  int itemCount,
  IndexedWidgetBuilder itemBuilder,
});

/// The default grouped list: each section's header stays pinned to the top
/// while its rows scroll under it, then the next header pushes it off
/// (Trans. days, the currency picker's letters).
class StickySectionList extends StatelessWidget {
  const StickySectionList({required this.sections, this.gap = 0, super.key});

  final List<StickySection> sections;

  /// Space after each section, showing what is behind the list.
  final double gap;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        for (final s in sections) ...[
          SliverMainAxisGroup(
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: _PinnedHeader(s.header, s.headerHeight),
              ),
              SliverList.builder(
                itemCount: s.itemCount,
                itemBuilder: s.itemBuilder,
              ),
            ],
          ),
          if (gap > 0) SliverToBoxAdapter(child: SizedBox(height: gap)),
        ],
      ],
    );
  }
}

class _PinnedHeader extends SliverPersistentHeaderDelegate {
  _PinnedHeader(this.child, this.height);

  final Widget child;
  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      SizedBox(height: height, child: child);

  @override
  bool shouldRebuild(_PinnedHeader old) =>
      old.child != child || old.height != height;
}

/// The default section header: a small grey label on the panel shade, with
/// the panel line under it (Money Manager's letter header), and an optional
/// [trailing] at the right (an account group's subtotal).
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.label, {this.trailing, super.key});

  final String label;
  final Widget? trailing;

  static const double height = 28;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      height: height,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: palette.panelShade,
        border: Border(bottom: BorderSide(color: palette.panelLine)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OewangFonts.sans(
                color: palette.mutedForeground,
                fontSize: OewangFonts.small,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
