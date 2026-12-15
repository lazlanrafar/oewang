import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_drawer_host.dart';
import 'package:oewang/components/atoms/inputs/bases/input_base_field_row.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_currency.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/atoms/section_label.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/molecules/segmented_tabs.dart';
import 'package:oewang/components/organisms/debts/debts_form_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/contact.dart';
import 'package:oewang/domain/models/debt.dart';

final debtFormVmProvider = ChangeNotifierProvider.autoDispose
    .family<DebtFormViewModel, Debt?>(
      (ref, editing) => DebtFormViewModel(
        debts: ref.watch(debtsRepositoryProvider),
        contacts: ref.watch(contactsRepositoryProvider),
        editing: editing,
      ),
    );

/// Create / edit a debt. On edit the type and contact are fixed, as in the
/// old app; only the amount, due date and notes change. A new debt is in
/// the workspace currency (the API's default).
class DebtFormScreen extends ConsumerStatefulWidget {
  const DebtFormScreen({super.key, this.debt});

  final Debt? debt;

  @override
  ConsumerState<DebtFormScreen> createState() => _DebtFormScreenState();
}

class _DebtFormScreenState extends ConsumerState<DebtFormScreen> {
  static const _labelWidth = 110.0;
  late final TextEditingController _notes = TextEditingController(
    text: widget.debt?.description ?? '',
  );
  final _notesFocus = FocusNode();

  // A new debt opens on its first field once, as the transaction form does;
  // build() re-runs on every change, so this guards it.
  bool _autoOpened = false;

  @override
  void dispose() {
    _notes.dispose();
    _notesFocus.dispose();
    super.dispose();
  }

  Future<void> _onSave() async {
    final vm = ref.read(debtFormVmProvider(widget.debt));
    final res = await vm.submit();
    if (res == null || !mounted) return;
    res.fold(
      (_) {
        ref.read(debtsRevisionProvider.notifier).bump();
        Navigator.of(context).pop(true);
      },
      (_) {
        /* error rendered via VM */
      },
    );
  }

  Future<void> _newContact(DebtFormViewModel vm) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New contact'),
        content: Input(
          controller: controller,
          autofocus: true,
          hintText: 'Name',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name != null && name.isNotEmpty) await vm.addContact(name);
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(debtFormVmProvider(widget.debt));
    final palette = context.palette;
    Contact? selected;
    for (final c in vm.contactOptions) {
      if (c.id == vm.state.contactId) selected = c;
    }

    return Scaffold(
      // FormDrawerHost keeps the form above the keyboard itself, so a panel
      // that replaces the keyboard lands at the bottom at once.
      resizeToAvoidBottomInset: false,
      appBar: PageAppBar(
        title: vm.isEditing ? 'Edit' : 'Add',
        backLabel: 'Debts',
      ),
      // The host keeps the form clear of the home indicator itself, so an
      // open panel runs to the screen's edge.
      body: SafeArea(
        bottom: false,
        child: FormDrawerHost(
          // Below the host, so this context reaches its panel controller.
          child: Builder(
            builder: (context) {
              final currency =
                  widget.debt?.currency ??
                  ref
                      .watch(currentWorkspaceProvider)
                      .valueOrNull
                      ?.currencyCode ??
                  'IDR';

              // Contact -> Amount -> Notes, each step opening the next only
              // while it is still empty, as the transaction form does. The
              // due date is optional, so the chain passes it by.
              void focusNotes() {
                if (vm.state.description.isNotEmpty) return;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _notesFocus.requestFocus();
                });
              }

              void openAmount() {
                if ((vm.state.amount ?? Decimal.zero) != Decimal.zero) {
                  return focusNotes();
                }
                openAmountDrawer(
                  context,
                  id: 'Amount',
                  initial: vm.state.amount ?? Decimal.zero,
                  currency: currency,
                  onChanged: vm.setAmount,
                  onSubmitted: (_) => focusNotes(),
                );
              }

              EntitySelect<Contact> contactEntity() => EntitySelect<Contact>(
                value: selected,
                items: vm.contactOptions,
                labelOf: (c) => c.name,
                idOf: (c) => c.id,
                searchable: true,
                onSelected: (c) {
                  vm.setContact(c.id);
                  openAmount();
                },
              );

              // Once the contacts are in: a panel opened earlier would keep
              // its empty list.
              if (!_autoOpened && !vm.isEditing && !vm.loadingContacts) {
                _autoOpened = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  if (vm.contactOptions.isEmpty) return openAmount();
                  contactEntity().open(
                    context,
                    id: 'Contact',
                    fallbackTitle: 'Contact',
                  );
                });
              }

              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (!vm.isEditing)
                    OewangSegmentedTabs<DebtType>(
                      selected: vm.state.type,
                      onChanged: vm.setType,
                      segments: const [
                        SegmentItem(
                          value: DebtType.receivable,
                          label: 'Owed to you',
                        ),
                        SegmentItem(value: DebtType.payable, label: 'You owe'),
                      ],
                    ),
                  if (vm.isEditing)
                    FormFieldRow(
                      label: 'Contact',
                      labelWidth: _labelWidth,
                      underline: true,
                      child: Text(
                        vm.editingContactName,
                        style: OewangFonts.sans(color: palette.foreground),
                      ),
                    )
                  else
                    Input(
                      context: InputContext.select,
                      label: 'Contact',
                      labelWidth: _labelWidth,
                      placeholder: 'Choose a contact',
                      trailing: TextButton(
                        onPressed: () => _newContact(vm),
                        child: Text('New', style: OewangFonts.sans()),
                      ),
                      entity: contactEntity(),
                    ),
                  Input(
                    context: InputContext.amount,
                    label: 'Amount',
                    labelWidth: _labelWidth,
                    currency: currency,
                    amount: vm.state.amount,
                    onAmountChanged: vm.setAmount,
                    onAmountSubmitted: (_) => focusNotes(),
                  ),
                  Input(
                    context: InputContext.date,
                    label: 'Due date',
                    labelWidth: _labelWidth,
                    placeholder: 'Optional',
                    date: vm.state.dueDate,
                    onDateChanged: vm.setDueDate,
                  ),
                  const SizedBox(height: 24),
                  Container(height: 8, color: palette.muted),
                  const SectionLabel('Notes'),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Input(
                      controller: _notes,
                      focusNode: _notesFocus,
                      hintText: 'Optional note',
                      maxLines: 5,
                      minLines: 3,
                      onChanged: vm.setDescription,
                    ),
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
