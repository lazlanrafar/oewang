import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_select.dart';
import 'package:oewang/components/atoms/section_label.dart';
import 'package:oewang/components/molecules/empty_state.dart';
import 'package:oewang/components/molecules/list_row.dart';
import 'package:oewang/components/molecules/text_field_dialog.dart';
import 'package:oewang/components/organisms/transactions/transactions_items_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/category.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/transaction.dart';

final transactionItemsVmProvider = ChangeNotifierProvider.autoDispose
    .family<TransactionItemsViewModel, Transaction>(
      (ref, t) => TransactionItemsViewModel(
        items: ref.watch(transactionItemsRepositoryProvider),
        categories: ref.watch(categoriesRepositoryProvider),
        transactionId: t.id,
        type: t.type,
      ),
    );

/// A transaction's line items: name, category and amount (MOB-11). A writer
/// taps an item to move it to another category with the form's category
/// panel, or back to none, and adds one by name and amount; [readOnly] (a
/// viewer, MOB-5) only lists them. A viewer sees nothing for a transaction
/// without items unless [showEmpty].
class TransactionItemsSection extends ConsumerWidget {
  const TransactionItemsSection({
    required this.transaction,
    this.readOnly = false,
    this.showEmpty = false,
    super.key,
  });

  final Transaction transaction;
  final bool readOnly;
  final bool showEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.watch(transactionItemsVmProvider(transaction));
    final palette = context.palette;
    if (vm.loading) return const SizedBox.shrink();
    if (vm.error case final e?) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          e.message,
          style: OewangFonts.sans(
            color: palette.mutedForeground,
            fontSize: OewangFonts.small,
          ),
        ),
      );
    }
    if (vm.items.isEmpty && readOnly) {
      return showEmpty
          ? const EmptyState(message: 'No line items')
          : const SizedBox.shrink();
    }

    void done(AppError? error) {
      if (!context.mounted) return;
      if (error == null) {
        // The row's "+N" is the API's count: reload the list to read it.
        ref.read(transactionsRevisionProvider.notifier).bump();
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }

    Future<void> pick(Category? c, String itemId) async {
      final item = vm.items.firstWhere((i) => i.id == itemId);
      done(await vm.setCategory(item, c));
    }

    Future<void> add() async {
      final name = await showTextFieldDialog(
        context,
        title: 'Add item',
        confirmLabel: 'Next',
        placeholder: 'Name',
      );
      if (name == null || !context.mounted) return;
      final amount = await showTextFieldDialog(
        context,
        title: name,
        confirmLabel: 'Add',
        message: 'Amount in ${transaction.amount.currency}',
        placeholder: '0',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      );
      if (amount == null) return;
      done(await vm.add(name, amount));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Items'),
        for (final item in vm.items)
          ListRow(
            dense: true,
            title: item.name,
            subtitle: vm.categoryName(item.categoryId) ?? 'No category',
            value: Money(
              amount: item.amount,
              currency: transaction.amount.currency,
            ).format(),
            onTap: readOnly || vm.savingId != null
                ? null
                : () =>
                      EntitySelect<Category>(
                        gridColumns: 3,
                        leadingOf: (c) => c.emoji,
                        value: vm.categories
                            .where((c) => c.id == item.categoryId)
                            .firstOrNull,
                        items: vm.categories,
                        labelOf: (c) => c.name,
                        idOf: (c) => c.id,
                        onSelected: (c) => pick(c, item.id),
                        onClear: item.categoryId == null
                            ? null
                            : () => pick(null, item.id),
                        clearLabel: 'No category',
                      ).open(
                        context,
                        id: 'Item ${item.id}',
                        fallbackTitle: 'Category',
                      ),
          ),
        if (!readOnly)
          ListRow(
            dense: true,
            icon: CupertinoIcons.add,
            title: 'Add item',
            onTap: vm.savingId != null ? null : add,
          ),
      ],
    );
  }
}

/// A viewer's look at a transaction: its items, read-only (MOB-5, MOB-11).
Future<void> showTransactionItemsSheet(BuildContext context, Transaction t) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: TransactionItemsSection(
            transaction: t,
            readOnly: true,
            showEmpty: true,
          ),
        ),
      ),
    );
