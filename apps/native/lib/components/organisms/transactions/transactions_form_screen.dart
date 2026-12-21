import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/molecules/confirm_dialog.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/molecules/segmented_tabs.dart';
import 'package:oewang/components/organisms/transactions/transactions_form_view_model.dart';
import 'package:oewang/components/organisms/transactions/transactions_items_section.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/category.dart';
import 'package:oewang/domain/models/receipt_draft.dart';
import 'package:oewang/domain/models/transaction.dart';
import 'package:oewang/domain/models/wallet.dart';

final transactionFormVmProvider = ChangeNotifierProvider.autoDispose
    .family<
      TransactionFormViewModel,
      ({Transaction? editing, ReceiptDraft? receipt})
    >(
      (ref, open) => TransactionFormViewModel(
        transactions: ref.watch(transactionsRepositoryProvider),
        wallets: ref.watch(walletsRepositoryProvider),
        categories: ref.watch(categoriesRepositoryProvider),
        vault: ref.watch(vaultRepositoryProvider),
        editing: open.editing,
        receipt: open.receipt,
      ),
    );

/// Returns the first element matching [test], or `null`.
T? _firstOrNull<T>(Iterable<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// Width of the label column, so values start 83pt from the edge as in
/// Money Manager.
const double _labelWidth = 67;

/// Copies the view model's text into a field only when the two differ, so
/// typing mid-text keeps the cursor and a reset (Continue) still clears it.
void _syncText(TextEditingController controller, String text) {
  if (controller.text == text) return;
  controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({super.key, this.transaction, this.receipt});

  /// When non-null the form opens in edit mode for this transaction.
  final Transaction? transaction;

  /// A scanned receipt to prefill a new transaction from (MOB-8).
  final ReceiptDraft? receipt;

  @override
  ConsumerState<TransactionFormScreen> createState() =>
      _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  // Guards the auto-open below to fire exactly once per screen instance —
  // build() re-runs on every vm change (amount typed, category picked, ...),
  // but initState-style "on open" behavior needs to survive that.
  bool _autoOpenedAmount = false;

  // Set when the user reaches the end of Amount before wallets/categories
  // have finished loading. A grid picker's item list is frozen at the moment
  // `.open()` is called — opening it while `vm.loadingPickers` is still true
  // would show an empty grid that never fills in once the data arrives, since
  // nothing re-opens it. Instead we wait and open once loading finishes.
  bool _pendingAdvanceFromAmount = false;

  // Note's focus, so picking the account can move on to it as Money Manager
  // does. With autocomplete on, the Autocomplete owns the node it hands to
  // its field; this keeps a reference to it.
  final FocusNode _noteFocus = FocusNode();
  FocusNode? _autocompleteNoteFocus;
  final _noteController = TextEditingController();
  // Owned by the Autocomplete; kept so Continue's reset reaches its field.
  TextEditingController? _autocompleteNoteController;

  @override
  void dispose() {
    _noteFocus.dispose();
    _noteController.dispose();
    super.dispose();
  }

  // The old app's one delete was a swipe that only one transaction setting
  // turned on, and that setting went with its API; edit mode is where a
  // delete now lives.
  Future<void> _delete(TransactionFormViewModel vm) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete transaction?',
      message: 'Are you sure you want to delete this transaction?',
    );
    if (!confirmed || !mounted) return;
    final res = await vm.delete();
    if (!mounted) return;
    res.fold(
      (_) {
        ref.read(transactionsRevisionProvider.notifier).bump();
        Navigator.of(context).pop(true);
      },
      (error) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(
      transactionFormVmProvider((
        editing: widget.transaction,
        receipt: widget.receipt,
      )),
    );
    final palette = context.palette;
    _syncText(_noteController, vm.state.note);
    if (_autocompleteNoteController case final c?) _syncText(c, vm.state.note);

    final title = switch (vm.state.type) {
      TransactionType.income => 'Income',
      TransactionType.expense => 'Expense',
      _ => 'Transfer',
    };

    final settings = ref.watch(transactionSettingsProvider).valueOrNull;
    final isAutocomplete = settings?.autocomplete ?? true;
    final inputOrder = settings?.inputOrder ?? 'Amount';

    // The amount is saved in the selected wallet's currency; before one is
    // picked (or while wallets load) show the workspace's base currency.
    // Read live, not captured: an open keypad's builder outlives this build,
    // and the workspace may still be loading when it first opens.
    ref.watch(currentWorkspaceProvider);
    String amountCurrency() {
      final base = ref.read(currentWorkspaceProvider).valueOrNull?.currencyCode;
      return _firstOrNull(
            vm.walletOptions,
            (w) => w.id == vm.state.walletId,
          )?.currency ??
          widget.transaction?.amount.currency ??
          (base == null || base.isEmpty ? 'IDR' : base);
    }

    return Scaffold(
      // FormDrawerHost keeps the form above the keyboard itself, so a panel
      // that replaces the keyboard lands at the bottom at once.
      resizeToAvoidBottomInset: false,
      appBar: PageAppBar(title: title, backLabel: 'Trans.'),
      // The host keeps the form clear of the home indicator itself, so an
      // open panel can run to the screen's edge as Money Manager's do.
      body: SafeArea(
        bottom: false,
        child: FormDrawerHost(
          // A Builder here (below FormDrawerHost/FormDrawerScope in the tree)
          // gives this `context` — shadowing the outer build(context) — the
          // descendant relationship FormDrawerScope.maybeOf needs. The outer
          // context is an ancestor of FormDrawerHost, so using it for any
          // .open()/openAmountDrawer() call below would silently no-op.
          child: Builder(
            builder: (context) {
              // Step-through chain: date -> amount -> (category -> account) or
              // (from -> to) for transfer. Each entity's onSelected both commits
              // the value and opens the next field's drawer, so the user never
              // has to tap the next field themselves — see
              // FormDrawerController.open/close in input_base_drawer_host.dart
              // for why close() runs before opening next.
              //
              // These are FUNCTIONS, not values, so every `.open()` call below
              // reads `vm.walletOptions`/`vm.categoryOptions` live at the
              // moment it's invoked. The auto-advance calls (openAfterAmount,
              // the onSelected chain, the auto-opened keypad's onSubmit) are
              // all stored inside a drawer's builder closure the first time it
              // opens and reused unchanged on every later rebuild — a `final`
              // entity captured then would freeze whatever wallets/categories
              // had loaded (or hadn't) at that instant.
              // The picker's pencil and "Add", as in Money Manager: off to the
              // settings screen, then list again for when the user is back.
              Future<void> visit(String route) async {
                await context.push(route);
                await vm.reloadPickers();
              }

              // After the account (or To), Money Manager moves on to Note
              // with the keyboard up, once the panel has gone.
              void advanceToNote() {
                if (vm.state.note.isNotEmpty) return;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  (isAutocomplete ? _autocompleteNoteFocus : _noteFocus)
                      ?.requestFocus();
                });
              }

              void editAccounts() => visit(AppRoutes.accountsSettings);
              void addAccount() => visit(AppRoutes.accountForm);

              EntitySelect<Wallet> toWalletEntity() => EntitySelect<Wallet>(
                sheetTitle: 'To',
                gridColumns: 3,
                onEdit: editAccounts,
                onAdd: addAccount,
                value: _firstOrNull(
                  vm.walletOptions,
                  (w) => w.id == vm.state.toWalletId,
                ),
                items: vm.walletOptions,
                labelOf: (w) => w.name,
                idOf: (w) => w.id,
                onSelected: (w) {
                  vm.setToWallet(w.id);
                  advanceToNote();
                },
              );
              EntitySelect<Wallet> fromWalletEntity() => EntitySelect<Wallet>(
                sheetTitle: 'From',
                gridColumns: 3,
                onEdit: editAccounts,
                onAdd: addAccount,
                value: _firstOrNull(
                  vm.walletOptions,
                  (w) => w.id == vm.state.walletId,
                ),
                items: vm.walletOptions,
                labelOf: (w) => w.name,
                idOf: (w) => w.id,
                onSelected: (w) {
                  vm.setWallet(w.id);
                  // Only step-through chain on the initial fill — re-picking
                  // From on an already-filled form shouldn't reopen To.
                  if (vm.state.toWalletId == null) {
                    toWalletEntity().open(
                      context,
                      id: 'To',
                      fallbackTitle: 'To',
                    );
                  }
                },
              );
              EntitySelect<Wallet> accountEntity() => EntitySelect<Wallet>(
                gridColumns: 3,
                onEdit: editAccounts,
                onAdd: addAccount,
                value: _firstOrNull(
                  vm.walletOptions,
                  (w) => w.id == vm.state.walletId,
                ),
                items: vm.walletOptions,
                labelOf: (w) => w.name,
                idOf: (w) => w.id,
                onSelected: (w) {
                  vm.setWallet(w.id);
                  advanceToNote();
                },
              );
              EntitySelect<Category> categoryEntity() => EntitySelect<Category>(
                gridColumns: 3,
                onEdit: () => visit(
                  vm.state.type == TransactionType.income
                      ? AppRoutes.categoriesIncome
                      : AppRoutes.categoriesExpense,
                ),
                leadingOf: (c) => c.emoji,
                value: _firstOrNull(
                  vm.categoryOptions,
                  (c) => c.id == vm.state.categoryId,
                ),
                items: vm.categoryOptions,
                labelOf: (c) => c.name,
                idOf: (c) => c.id,
                onSelected: (c) {
                  vm.setCategory(c.id);
                  // Only step-through chain on the initial fill — re-picking
                  // Category on an already-filled form shouldn't reopen Account.
                  if (vm.state.walletId == null) {
                    accountEntity().open(
                      context,
                      id: 'Account',
                      fallbackTitle: 'Account',
                    );
                  }
                },
              );

              void openAfterAmount() {
                if (vm.loadingPickers) {
                  _pendingAdvanceFromAmount = true;
                  return;
                }
                // Only step-through chain on the initial fill — resubmitting
                // Amount on an already-filled form shouldn't reopen the next
                // field if it's already picked.
                if (vm.state.type == TransactionType.transfer) {
                  if (vm.state.walletId == null) {
                    fromWalletEntity().open(
                      context,
                      id: 'From',
                      fallbackTitle: 'From',
                    );
                  }
                } else {
                  if (vm.state.categoryId == null) {
                    categoryEntity().open(
                      context,
                      id: 'Category',
                      fallbackTitle: 'Category',
                    );
                  }
                }
              }

              // Wallets/categories finished loading after openAfterAmount()
              // deferred — open now, with this build's freshly-loaded entities.
              if (_pendingAdvanceFromAmount && !vm.loadingPickers) {
                _pendingAdvanceFromAmount = false;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  openAfterAmount();
                });
              }

              // Auto open first input based on inputOrder setting — only for
              // a genuinely new transaction. Editing one starts already
              // "filled", so the chain shouldn't fire at all. `_autoOpenedAmount`
              // still flips on the very first build regardless, so clearing
              // Amount back to 0 later while editing doesn't retrigger this.
              if (!_autoOpenedAmount) {
                _autoOpenedAmount = true;
                if (vm.state.amount == Decimal.zero) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    final controller = FormDrawerScope.maybeOf(context);
                    if (inputOrder == 'Account' || inputOrder == 'Category') {
                      openAfterAmount();
                    } else {
                      controller?.open(
                        'Amount',
                        (_) => AmountKeypad(
                          initial: vm.state.amount,
                          title: 'Amount',
                          currency: amountCurrency(),
                          workspaceTabs: true,
                          onChanged: vm.setAmount,
                          onSubmit: (v) {
                            controller.close();
                            openAfterAmount();
                          },
                          onClose: controller.close,
                        ),
                      );
                    }
                  });
                }
              }

              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  OewangSegmentedTabs<TransactionType>(
                    selected: vm.state.type,
                    onChanged: vm.setType,
                    segments: const [
                      SegmentItem(
                        value: TransactionType.income,
                        label: 'Income',
                      ),
                      SegmentItem(
                        value: TransactionType.expense,
                        label: 'Expense',
                      ),
                      SegmentItem(
                        value: TransactionType.transfer,
                        label: 'Transfer',
                      ),
                    ],
                  ),
                  Input(
                    context: InputContext.date,
                    date: vm.state.date,
                    onDateChanged: (d) {
                      // A transaction keeps a day, not a time: the API is
                      // sent noon, so the time-input setting has no effect.
                      vm.setDate(d);
                      // Only step-through chain on the initial fill —
                      // re-picking Date on an already-filled form shouldn't
                      // reopen Amount.
                      if (vm.state.amount == Decimal.zero) {
                        openAmountDrawer(
                          context,
                          id: 'Amount',
                          initial: vm.state.amount,
                          workspaceTabs: true,
                          onChanged: vm.setAmount,
                          onSubmitted: (_) => openAfterAmount(),
                        );
                      }
                    },
                    labelPosition: InputLabelPosition.left,
                    variant: InputVariant.underline,
                    labelWidth: _labelWidth,
                  ),

                  _AmountRow(
                    vm: vm,
                    currency: amountCurrency(),
                    onSubmitted: (_) => openAfterAmount(),
                  ),

                  if (vm.state.type == TransactionType.transfer) ...[
                    _TransferWalletsRow(
                      vm: vm,
                      fromEntity: fromWalletEntity(),
                      toEntity: toWalletEntity(),
                    ),
                    if (vm.needsToAmount)
                      Input(
                        context: InputContext.currency,
                        label: 'Received',
                        labelWidth: _labelWidth,
                        amount: vm.state.toAmount ?? Decimal.zero,
                        currency: vm.toCurrency!,
                        onAmountChanged: vm.setToAmount,
                      ),
                  ] else ...[
                    Input(
                      context: InputContext.select,
                      label: 'Category',
                      labelWidth: _labelWidth,
                      entity: categoryEntity(),
                    ),
                    Input(
                      context: InputContext.select,
                      label: 'Account',
                      labelWidth: _labelWidth,
                      entity: accountEntity(),
                    ),
                  ],
                  FormFieldRow(
                    label: 'Note',
                    labelWidth: _labelWidth,
                    child: isAutocomplete
                        ? Autocomplete<String>(
                            initialValue: TextEditingValue(text: vm.state.note),
                            optionsBuilder: (textEditingValue) {
                              if (textEditingValue.text.isEmpty) {
                                return const Iterable<String>.empty();
                              }
                              final history = vm.transactionsHistory
                                  .map((t) => t.name ?? t.description ?? '')
                                  .where((s) => s.isNotEmpty)
                                  .toSet()
                                  .toList();
                              return history.where(
                                (opt) => opt.toLowerCase().contains(
                                  textEditingValue.text.toLowerCase(),
                                ),
                              );
                            },
                            onSelected: vm.setNote,
                            fieldViewBuilder:
                                (
                                  context,
                                  textController,
                                  focusNode,
                                  onFieldSubmitted,
                                ) {
                                  _autocompleteNoteFocus = focusNode;
                                  _autocompleteNoteController = textController;
                                  return Input(
                                    variant: InputVariant.underline,
                                    clearable: true,
                                    controller: textController,
                                    focusNode: focusNode,
                                    onChanged: vm.setNote,
                                    onSubmitted: (_) => onFieldSubmitted(),
                                  );
                                },
                          )
                        : Input(
                            variant: InputVariant.underline,
                            clearable: true,
                            focusNode: _noteFocus,
                            controller: _noteController,
                            onChanged: vm.setNote,
                          ),
                  ),
                  const SizedBox(height: 27),
                  Container(height: 9, color: palette.muted),
                  const SizedBox(height: 12),
                  // Keyed per draft: Continue clears attachmentIds, and the
                  // tiles (and any upload still running) go with them.
                  _DescriptionRow(key: ValueKey(vm.draft), vm: vm),
                  if (widget.transaction case final t?)
                    TransactionItemsSection(
                      transaction: t,
                      readOnly: !ref.watch(canWriteProvider),
                    ),
                  if (vm.save.error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        vm.save.error!.message,
                        textAlign: TextAlign.center,
                        style: OewangFonts.sans(color: OewangColors.coral),
                      ),
                    ),
                  _ActionRow(
                    vm: vm,
                    onDelete: ref.watch(canWriteProvider)
                        ? () => _delete(vm)
                        : null,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.vm,
    required this.currency,
    this.onSubmitted,
  });
  final TransactionFormViewModel vm;
  final String currency;

  /// Fires once the keypad's OK is tapped — the parent uses this to open the
  /// next field's drawer (category/account, or from/to for a transfer).
  final ValueChanged<Decimal>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Input(
      context: InputContext.currency,
      label: 'Amount',
      labelWidth: _labelWidth,
      amount: vm.state.amount,
      currency: currency,
      onAmountChanged: vm.setAmount,
      onAmountSubmitted: onSubmitted,
    );
  }
}

class _TransferWalletsRow extends StatelessWidget {
  const _TransferWalletsRow({
    required this.vm,
    required this.fromEntity,
    required this.toEntity,
  });
  final TransactionFormViewModel vm;
  final EntitySelect<Wallet> fromEntity;
  final EntitySelect<Wallet> toEntity;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Input(
                context: InputContext.select,
                label: 'From',
                labelWidth: _labelWidth,
                entity: fromEntity,
              ),
              Input(
                context: InputContext.select,
                label: 'To',
                labelWidth: _labelWidth,
                entity: toEntity,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Swap',
          onPressed: vm.swapWallets,
          icon: Icon(
            CupertinoIcons.arrow_up_arrow_down,
            color: palette.mutedForeground,
          ),
        ),
      ],
    );
  }
}

/// One picked or already-uploaded receipt image. `localPath` is set for a
/// freshly-picked image (gives an instant local preview while it uploads);
/// `id`/`existingBytes` are set once it has a vault id (either immediately
/// after upload, or seeded from `vm.state.attachmentIds` in edit mode, where
/// `existingBytes` is the thumbnail, fetched lazily).
class _AttachmentTile {
  _AttachmentTile.local(this.localPath) : id = null, existingBytes = null;
  _AttachmentTile.existing(this.id) : localPath = null, existingBytes = null;

  final String? localPath;
  String? id;
  Uint8List? existingBytes;
  bool uploading = false;
  AppError? error;

  ImageProvider? get preview {
    if (localPath != null) return FileImage(File(localPath!));
    if (existingBytes != null) return MemoryImage(existingBytes!);
    return null;
  }
}

/// Multi-line description (variant-styled [Input]) plus receipt image
/// attachments, shown as a 2-column grid. Each picked image uploads to the
/// vault immediately; its returned id rides along on the transaction draft
/// as `attachmentIds` when the form is saved. Tapping a tile opens a
/// full-screen preview; the × removes it (doesn't delete it from the vault).
class _DescriptionRow extends ConsumerStatefulWidget {
  const _DescriptionRow({required this.vm, super.key});
  final TransactionFormViewModel vm;

  @override
  ConsumerState<_DescriptionRow> createState() => _DescriptionRowState();
}

class _DescriptionRowState extends ConsumerState<_DescriptionRow> {
  late final List<_AttachmentTile> _tiles = [
    for (final id in widget.vm.state.attachmentIds)
      _AttachmentTile.existing(id),
  ];

  @override
  void initState() {
    super.initState();
    for (final tile in _tiles) {
      unawaited(_loadExistingUrl(tile));
    }
  }

  // The tile shows the API's preview, never the whole file (D91).
  Future<void> _loadExistingUrl(_AttachmentTile tile) async {
    final res = await ref.read(vaultRepositoryProvider).thumbnail(tile.id!);
    if (!mounted) return;
    res.fold((bytes) => setState(() => tile.existingBytes = bytes), (_) {});
  }

  Future<void> _pickReceipt() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListRow(
              icon: CupertinoIcons.camera,
              title: 'Take photo',
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListRow(
              icon: CupertinoIcons.photo_on_rectangle,
              title: 'Choose from gallery',
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    if (source == ImageSource.gallery) {
      final picked = await ImagePicker().pickMultiImage(
        maxWidth: 1600,
        imageQuality: 85,
      );
      for (final file in picked) {
        _addAndUpload(file);
      }
    } else {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked != null) _addAndUpload(picked);
    }
  }

  void _addAndUpload(XFile file) {
    final tile = _AttachmentTile.local(file.path)..uploading = true;
    setState(() => _tiles.add(tile));
    unawaited(_upload(tile, file));
  }

  Future<void> _upload(_AttachmentTile tile, XFile file) async {
    final res = await widget.vm.uploadAttachment(File(file.path));
    if (!mounted) return;
    res.fold(
      (vaultFile) {
        tile
          ..id = vaultFile.id
          ..uploading = false;
        widget.vm.addAttachment(vaultFile.id);
        setState(() {});
      },
      (err) {
        tile
          ..uploading = false
          ..error = err;
        setState(() {});
      },
    );
  }

  void _removeTile(_AttachmentTile tile) {
    setState(() => _tiles.remove(tile));
    if (tile.id != null) widget.vm.removeAttachment(tile.id!);
  }

  void _previewTile(_AttachmentTile tile) {
    final image = tile.preview;
    if (image == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _AttachmentPreviewPage(image: image),
      ),
    );
  }

  final _descriptionController = TextEditingController();

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    _syncText(_descriptionController, widget.vm.state.description);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Input(
                  hintText: 'Description',
                  variant: InputVariant.underline,
                  maxLines: 5,
                  minLines: 1,
                  controller: _descriptionController,
                  onChanged: widget.vm.setDescription,
                ),
              ),
              // Attaching uploads to the vault, the plan's `vault` (D128).
              if (ref.watch(planAllowsProvider('vault')))
                IconButton(
                  onPressed: _pickReceipt,
                  tooltip: 'Attach receipt',
                  icon: Icon(
                    CupertinoIcons.camera,
                    color: palette.mutedForeground,
                  ),
                ),
            ],
          ),
          if (_tiles.isNotEmpty) ...[
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _tiles.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.3,
              ),
              itemBuilder: (context, i) {
                final tile = _tiles[i];
                final preview = tile.preview;
                return GestureDetector(
                  onTap: () => _previewTile(tile),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.muted,
                          border: tile.error != null
                              ? Border.all(color: OewangColors.coral)
                              : null,
                        ),
                        child: preview != null
                            ? Image(image: preview, fit: BoxFit.cover)
                            : null,
                      ),
                      if (tile.uploading)
                        Positioned.fill(
                          child: ColoredBox(
                            color: OewangColors.scrim.withValues(alpha: 0.4),
                            child: const Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: OewangColors.onFill,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (tile.error != null)
                        const Positioned(
                          left: 4,
                          bottom: 4,
                          child: Icon(
                            CupertinoIcons.exclamationmark_circle,
                            size: 18,
                            color: OewangColors.coral,
                          ),
                        ),
                      Positioned(
                        top: -6,
                        right: -6,
                        child: IconButton(
                          tooltip: 'Remove receipt',
                          onPressed: () => _removeTile(tile),
                          icon: Icon(
                            CupertinoIcons.xmark_circle_fill,
                            color: palette.foreground,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Full-screen pinch-to-zoom preview for a tapped receipt tile.
class _AttachmentPreviewPage extends StatelessWidget {
  const _AttachmentPreviewPage({required this.image});
  final ImageProvider image;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OewangColors.scrim,
      body: Stack(
        children: [
          Center(
            child: InteractiveViewer(child: Image(image: image)),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  CupertinoIcons.xmark,
                  color: OewangColors.onFill,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Money Manager's bottom buttons. A new transaction gets Save and Continue
/// (save, then start another). An opened one gets Delete until a field
/// changes, then a single Save.
class _ActionRow extends ConsumerWidget {
  const _ActionRow({required this.vm, this.onDelete});

  final TransactionFormViewModel vm;

  /// Null when the member may not write; the edit form then shows nothing.
  final VoidCallback? onDelete;

  Future<void> _onSave(
    BuildContext context,
    WidgetRef ref, {
    required bool keepOpen,
  }) async {
    final res = await vm.submit();
    if (res == null || !context.mounted) return;
    res.fold(
      (_) {
        ref.read(transactionsRevisionProvider.notifier).bump();
        if (keepOpen) {
          vm.resetForContinue();
        } else {
          Navigator.of(context).pop(true);
        }
      },
      (_) {
        /* error rendered by VM */
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final save = Button(
      label: 'Save',
      loading: vm.save.running,
      onPressed: vm.canSave
          ? () => _onSave(context, ref, keepOpen: false)
          : null,
    );

    final Widget row;
    if (vm.isEditing && !vm.isDirty) {
      if (onDelete == null) return const SizedBox.shrink();
      row = Row(
        children: [
          Expanded(
            child: Button(
              label: 'Delete',
              variant: ButtonVariant.outlined,
              leading: const Icon(CupertinoIcons.trash, size: 18),
              onPressed: onDelete,
            ),
          ),
          // Money Manager's Copy and Bookmark sit here; oewang has neither.
          const Spacer(flex: 2),
        ],
      );
    } else if (vm.isEditing) {
      row = save;
    } else {
      row = Row(
        children: [
          Expanded(child: save),
          const SizedBox(width: 8),
          SizedBox(
            width: 94,
            child: Button(
              label: 'Continue',
              variant: ButtonVariant.outlined,
              onPressed: vm.canSave
                  ? () => _onSave(context, ref, keepOpen: true)
                  : null,
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 28, 15, 16),
      child: row,
    );
  }
}
