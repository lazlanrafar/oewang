import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/organisms/settings/currency/settings_currency_picker_screen.dart';
import 'package:oewang/components/organisms/wallets/wallets_account_form_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/data/dto/currency_catalog.dart';
import 'package:oewang/domain/models/currency.dart';
import 'package:oewang/domain/models/wallet.dart';
import 'package:oewang/domain/models/wallet_group.dart';

final accountFormVmProvider = ChangeNotifierProvider.autoDispose
    .family<AccountFormViewModel, Wallet?>(
      (ref, editing) => AccountFormViewModel(
        wallets: ref.watch(walletsRepositoryProvider),
        groups: ref.watch(walletGroupsRepositoryProvider),
        editing: editing,
      ),
    );

/// Returns the first element matching [test], or `null`.
T? _firstOrNull<T>(Iterable<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// IMG_1836 — create/edit wallet form. The old screen's Description is left
/// out: a wallet has no description in the API. The amount is the balance to
/// arrive at: a change saves through `/v1/wallets/{id}/adjust` (TXN-3).
class AccountFormScreen extends ConsumerStatefulWidget {
  const AccountFormScreen({super.key, this.wallet});

  /// When non-null the form opens in edit mode for this wallet.
  final Wallet? wallet;

  @override
  ConsumerState<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends ConsumerState<AccountFormScreen> {
  static const _labelWidth = 100.0;

  late final TextEditingController _nameCtl;
  final _nameFocus = FocusNode();

  // A new account opens on its first field once, as the transaction form
  // does; build() re-runs on every change, so this guards it.
  bool _autoOpened = false;

  @override
  void initState() {
    super.initState();
    final vm = ref.read(accountFormVmProvider(widget.wallet));
    _nameCtl = TextEditingController(text: vm.state.name);
  }

  @override
  void dispose() {
    _nameCtl.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _onSave() async {
    final vm = ref.read(accountFormVmProvider(widget.wallet));
    final res = await vm.submit();
    if (res == null || !mounted) return;
    res.fold(
      (_) {
        ref.read(walletsRevisionProvider.notifier).bump();
        Navigator.of(context).pop(true);
      },
      (_) {
        /* error rendered via VM */
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(accountFormVmProvider(widget.wallet));
    final base =
        ref.watch(currentWorkspaceProvider).valueOrNull?.currencyCode ?? '';
    final currency = vm.state.currencyCode ?? base;
    final currencyInfo = _firstOrNull(
      CurrencyCatalog.all,
      (c) => c.code == currency,
    );
    final currencyLabel = currencyInfo?.displayLabel ?? currency;

    return Scaffold(
      // FormDrawerHost keeps the form above the keyboard itself, so a panel
      // that replaces the keyboard lands at the bottom at once.
      resizeToAvoidBottomInset: false,
      appBar: PageAppBar(
        title: vm.isEditing ? 'Edit' : 'Add',
        backLabel: 'Accounts',
      ),
      // The host keeps the form clear of the home indicator itself, so an
      // open panel runs to the screen's edge.
      body: SafeArea(
        bottom: false,
        child: FormDrawerHost(
          // Below the host, so this context reaches its panel controller.
          child: Builder(
            builder: (context) {
              // Group -> Name -> Amount, each step opening the next only
              // while it is still empty, as the transaction form does.
              void openAmount() {
                if ((vm.state.balance ?? Decimal.zero) != Decimal.zero) return;
                openAmountDrawer(
                  context,
                  id: 'Amount',
                  initial: vm.state.balance ?? Decimal.zero,
                  currency: currency,
                  onChanged: vm.setBalance,
                );
              }

              void focusName() {
                if (vm.state.name.isNotEmpty) return openAmount();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _nameFocus.requestFocus();
                });
              }

              EntitySelect<WalletGroup> groupEntity() =>
                  EntitySelect<WalletGroup>(
                    gridColumns: 3,
                    value: _firstOrNull(
                      vm.groupOptions,
                      (g) => g.id == vm.state.groupId,
                    ),
                    items: vm.groupOptions,
                    labelOf: (g) => g.name,
                    idOf: (g) => g.id,
                    onSelected: (g) {
                      vm.setGroup(g.id);
                      focusName();
                    },
                  );

              // Once the groups are in: a panel opened earlier would keep
              // its empty grid.
              if (!_autoOpened && !vm.isEditing && !vm.loadingGroups) {
                _autoOpened = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  if (vm.groupOptions.isEmpty) return focusName();
                  groupEntity().open(
                    context,
                    id: 'Group',
                    fallbackTitle: 'Group',
                  );
                });
              }

              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  Input(
                    context: InputContext.select,
                    label: 'Group',
                    variant: InputVariant.underline,
                    labelWidth: _labelWidth,
                    placeholder: 'Choose a group',
                    entity: groupEntity(),
                  ),
                  FormFieldRow(
                    label: 'Name',
                    labelWidth: _labelWidth,
                    child: Input(
                      controller: _nameCtl,
                      focusNode: _nameFocus,
                      variant: InputVariant.underline,
                      onChanged: vm.setName,
                      onSubmitted: (_) => openAmount(),
                    ),
                  ),
                  Input(
                    context: InputContext.amount,
                    label: 'Amount',
                    variant: InputVariant.underline,
                    labelWidth: _labelWidth,
                    amount: vm.state.balance,
                    onAmountChanged: vm.setBalance,
                    currency: currency,
                  ),
                  // Any currency for a new account; the API keeps one with no rate out of
                  // the totals. An existing account's is shown only: it locks once the
                  // account has transactions (WAL-6), which this list does not know.
                  if (vm.isEditing)
                    FormFieldRow(
                      label: 'Currency',
                      labelWidth: _labelWidth,
                      underline: true,
                      child: Text(
                        currencyLabel,
                        style: OewangFonts.sans(
                          color: context.palette.foreground,
                          fontSize: OewangFonts.callout,
                        ),
                      ),
                    )
                  else
                    Input(
                      context: InputContext.select,
                      label: 'Currency',
                      variant: InputVariant.underline,
                      labelWidth: _labelWidth,
                      displayValue: currencyLabel,
                      onTap: () async {
                        FormDrawerScope.maybeOf(context)?.close();
                        FocusManager.instance.primaryFocus?.unfocus();
                        final picked = await Navigator.of(context)
                            .push<CurrencyInfo>(
                              MaterialPageRoute(
                                builder: (_) => const CurrencyPickerScreen(),
                              ),
                            );
                        if (picked != null) vm.setCurrency(picked.code);
                      },
                    ),
                  if (vm.save.error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Text(
                        vm.save.error!.message,
                        textAlign: TextAlign.center,
                        style: OewangFonts.sans(color: OewangColors.coral),
                      ),
                    ),
                  // In the form, under the fields, as the transaction form
                  // has it: not pinned above the keyboard.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                    child: Button(
                      label: 'Save',
                      loading: vm.save.running,
                      onPressed: vm.canSave ? _onSave : null,
                    ),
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
