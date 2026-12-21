import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/molecules/empty_state.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/molecules/pull_to_refresh.dart';
import 'package:oewang/components/organisms/vault/vault_file_sheet.dart';
import 'package:oewang/components/organisms/vault/vault_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/result/result.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_radius.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/vault_file.dart';

final vaultVmProvider = ChangeNotifierProvider.autoDispose<VaultViewModel>(
  (ref) => VaultViewModel(ref.watch(vaultRepositoryProvider)),
);

/// The workspace's files (D90), as the web's `/vault` grid: search, type and
/// sort on the server, 30 at a time, previews from the API's thumbnails.
class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key, this.file});

  /// A file id from a tapped push (`?file=`, PUSH-5): its sheet opens over
  /// the grid.
  final String? file;

  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _openFile(widget.file);
  }

  @override
  void didUpdateWidget(VaultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.file != oldWidget.file) _openFile(widget.file);
  }

  /// After this frame, since it navigates: drops `file` from the location
  /// (so the same push opens it again), loads the file and opens its sheet.
  void _openFile(String? id) {
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      GoRouter.of(context).go(AppRoutes.vault);
      final vm = ref.read(vaultVmProvider);
      final res = await vm.file(id);
      if (!mounted) return;
      switch (res) {
        case Success(:final value):
          await showVaultFileSheet(
            context,
            vm: vm,
            file: value,
            canWrite: ref.read(canWriteProvider),
          );
        case Failure(:final error):
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                error is ServerError && error.statusCode == 404
                    ? 'That file was deleted or no longer exists.'
                    : error.message,
              ),
            ),
          );
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _upload(VaultViewModel vm) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
    if (picked == null) return;
    final error = await vm.upload(File(picked.path));
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(vaultVmProvider);
    final canWrite = ref.watch(canWriteProvider);
    // Uploads are the plan's `vault` feature (D128); reading stays open.
    final canUpload = canWrite && ref.watch(planAllowsProvider('vault'));
    final palette = context.palette;
    final muted = OewangFonts.sans(
      color: palette.mutedForeground,
      fontSize: OewangFonts.footnote,
    );
    final q = vm.query;

    Widget body;
    if (vm.files.isEmpty && vm.loading) {
      body = const Center(child: CircularProgressIndicator.adaptive());
    } else if (vm.files.isEmpty && vm.error != null) {
      body = Center(child: Text(vm.error!.message, style: muted));
    } else if (vm.files.isEmpty && q.isFiltered) {
      body = EmptyState(
        message: 'No files match these filters.',
        actionLabel: 'Clear filters',
        actionVariant: ButtonVariant.ghost,
        onAction: () {
          _search.clear();
          vm.setQuery(VaultQuery(sort: q.sort));
        },
      );
    } else if (vm.files.isEmpty) {
      body = const EmptyState(
        message: 'No files yet. Receipts and statements you upload land here.',
      );
    } else {
      body = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 400) unawaited(vm.loadMore());
          return false;
        },
        child: GridView.builder(
          padding: const EdgeInsets.all(OewangSpacing.lg),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: OewangSpacing.md,
            crossAxisSpacing: OewangSpacing.md,
            childAspectRatio: 0.78,
          ),
          itemCount: vm.files.length,
          itemBuilder: (_, i) => _Tile(
            vm: vm,
            file: vm.files[i],
            onTap: () => showVaultFileSheet(
              context,
              vm: vm,
              file: vm.files[i],
              canWrite: canWrite,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: PageAppBar(
        title: 'Vault',
        actions: [
          if (canUpload)
            vm.uploading
                ? const Padding(
                    padding: EdgeInsets.all(OewangSpacing.md),
                    child: CircularProgressIndicator.adaptive(),
                  )
                : IconButton(
                    tooltip: 'Upload',
                    onPressed: () => _upload(vm),
                    icon: const Icon(CupertinoIcons.square_arrow_up),
                  ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OewangSpacing.lg,
                OewangSpacing.sm,
                OewangSpacing.lg,
                0,
              ),
              child: Input(
                controller: _search,
                variant: InputVariant.filled,
                leadingIcon: CupertinoIcons.search,
                hintText: 'Search files',
                onSubmitted: (text) => vm.setQuery(
                  VaultQuery(search: text.trim(), type: q.type, sort: q.sort),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: OewangSpacing.lg),
              child: Row(
                children: [
                  for (final (type, label) in const [
                    (null, 'All'),
                    ('image', 'Images'),
                    ('pdf', 'PDFs'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: OewangSpacing.sm),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: q.type == type,
                        onSelected: (_) => vm.setQuery(
                          VaultQuery(
                            search: q.search,
                            type: type,
                            sort: q.sort,
                          ),
                        ),
                      ),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Sort',
                    initialValue: q.sort,
                    icon: const Icon(CupertinoIcons.sort_down),
                    onSelected: (sort) => vm.setQuery(
                      VaultQuery(search: q.search, type: q.type, sort: sort),
                    ),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'newest', child: Text('Newest')),
                      PopupMenuItem(value: 'name_asc', child: Text('Name A-Z')),
                      PopupMenuItem(
                        value: 'name_desc',
                        child: Text('Name Z-A'),
                      ),
                      PopupMenuItem(value: 'size_desc', child: Text('Largest')),
                      PopupMenuItem(value: 'size_asc', child: Text('Smallest')),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: PullToRefresh(onRefresh: vm.reload, child: body),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.vm, required this.file, required this.onTap});

  final VaultViewModel vm;
  final VaultFile file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    unawaited(vm.loadThumbnail(file));
    final thumb = vm.thumbnails[file.id];
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(OewangRadius.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(OewangRadius.lg),
              child: ColoredBox(
                color: palette.muted,
                child: SizedBox.expand(
                  child: thumb != null
                      ? Image.memory(thumb, fit: BoxFit.cover)
                      : Icon(
                          file.isImage
                              ? CupertinoIcons.photo
                              : CupertinoIcons.doc_text,
                          color: palette.mutedForeground,
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: OewangSpacing.xs),
          Text(
            file.name ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OewangFonts.sans(
              color: palette.foreground,
              fontSize: OewangFonts.small,
            ),
          ),
          Text(
            formatFileSize(file.size ?? 0),
            style: OewangFonts.sans(
              color: palette.mutedForeground,
              fontSize: OewangFonts.caption,
            ),
          ),
        ],
      ),
    );
  }
}
