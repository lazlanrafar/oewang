import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oewang/components/atoms/inputs/contexts/input_context_select.dart';
import 'package:oewang/components/molecules/confirm_dialog.dart';
import 'package:oewang/components/organisms/chat/chat_transaction_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/result/app_error.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_radius.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/category.dart';
import 'package:oewang/domain/models/wallet.dart';

final chatTransactionVmProvider =
    ChangeNotifierProvider.autoDispose<ChatTransactionViewModel>(
      (ref) => ChatTransactionViewModel(
        transactions: ref.watch(transactionsRepositoryProvider),
        items: ref.watch(transactionItemsRepositoryProvider),
        wallets: ref.watch(walletsRepositoryProvider),
        categories: ref.watch(categoriesRepositoryProvider),
      ),
    );

typedef _Json = Map<String, dynamic>;

/// The table a reply that saved transactions ends with (OEW-135, the web's
/// `chat-transaction-table.svelte`): "Saved N transactions", a row per
/// saved transaction, an items list per row that has items, and the month
/// total the last card carries. Every figure is a string the API formatted
/// (D27). [canEdit] (a writer, and only once the reply has finished) gives
/// each row a category and a wallet picker and a delete, and each item a
/// category picker; [onChanged] reads the conversation again afterwards,
/// since the API re-reads each card when it serves one.
class ChatTransactionTable extends ConsumerWidget {
  const ChatTransactionTable({
    required this.cards,
    this.canEdit = false,
    this.onChanged,
    super.key,
  });

  final List<Map<String, dynamic>> cards;
  final bool canEdit;
  final VoidCallback? onChanged;

  static String _s(Object? v) => v is String ? v : '';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final vm = canEdit ? ref.watch(chatTransactionVmProvider) : null;
    final muted = OewangFonts.sans(
      color: palette.mutedForeground,
      fontSize: OewangFonts.small,
    );
    final body = OewangFonts.sans(
      color: palette.foreground,
      fontSize: OewangFonts.footnote,
    );
    final live = cards.where((c) => c['deleted'] != true).toList();
    final total = cards.isEmpty ? null : cards.last['month_total_formatted'];

    Future<void> act(Future<AppError?> Function() run) async {
      final error = await run();
      if (!context.mounted) return;
      if (error != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
        return;
      }
      ref.read(transactionsRevisionProvider.notifier).bump();
      ref.read(walletsRevisionProvider.notifier).bump();
      onChanged?.call();
    }

    Future<Category?> pickCategory(String type, Object? selected) =>
        GridPickerSheet.show<Category>(
          context,
          title: 'Category',
          items: vm!.categoriesFor(type),
          labelOf: (c) => c.name,
          leadingOf: (c) => c.emoji,
          idOf: (c) => c.id,
          selectedId: selected is String ? selected : null,
        );

    Widget link(String text, VoidCallback? onTap) => GestureDetector(
      onTap: onTap,
      child: Text(
        text,
        style: onTap == null
            ? muted
            : muted.copyWith(decoration: TextDecoration.underline),
      ),
    );

    Widget row(_Json card) {
      final id = _s(card['transaction_id']);
      final name = _s(card['name']).isEmpty ? 'Untitled' : _s(card['name']);
      if (card['deleted'] == true) return Text('Deleted $name', style: muted);
      final type = _s(card['type']);
      final transfer = type == 'transfer';
      final edit = vm != null && vm.pending == null;
      final items = card['items'] is List
          ? card['items'] as List
          : const <Object?>[];
      final wallet = transfer
          ? '${_s(card['wallet_name'])} → ${_s(card['to_wallet_name'])}'
          : _s(card['wallet_name']);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: name,
                    style: body,
                    children: [
                      if (items.isNotEmpty)
                        TextSpan(
                          text: ' · ${items.length} items',
                          style: muted,
                        ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: OewangSpacing.sm,
                  children: [
                    if (!transfer)
                      link(
                        _s(card['category_name']).isEmpty
                            ? 'No category'
                            : _s(card['category_name']),
                        edit
                            ? () async {
                                final c = await pickCategory(
                                  type,
                                  card['category_id'],
                                );
                                if (c != null) {
                                  await act(() => vm.setCategory(id, c.id));
                                }
                              }
                            : null,
                      ),
                    link(
                      wallet,
                      edit && !transfer
                          ? () async {
                              final w = await GridPickerSheet.show<Wallet>(
                                context,
                                title: 'Account',
                                items: vm.wallets,
                                labelOf: (w) => w.name,
                                idOf: (w) => w.id,
                                selectedId: _s(card['wallet_id']),
                              );
                              if (w != null) {
                                await act(() => vm.setWallet(id, w.id));
                              }
                            }
                          : null,
                    ),
                    Text(_s(card['date']), style: muted),
                  ],
                ),
              ],
            ),
          ),
          Text(
            _s(card['amount_formatted']),
            style: OewangFonts.currency(
              color: palette.foreground,
              fontSize: OewangFonts.footnote,
            ),
          ),
          if (vm != null)
            IconButton(
              tooltip: 'Delete',
              visualDensity: VisualDensity.compact,
              onPressed: edit
                  ? () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Delete transaction?',
                        message: 'Are you sure you want to delete $name?',
                      );
                      if (ok) await act(() => vm.delete(id));
                    }
                  : null,
              icon: Icon(
                CupertinoIcons.trash,
                size: 18,
                color: palette.mutedForeground,
              ),
            ),
        ],
      );
    }

    Widget itemsOf(_Json card) {
      final id = _s(card['transaction_id']);
      final type = _s(card['type']);
      final items = (card['items'] as List).whereType<_Json>().toList();
      final edit = vm != null && vm.pending == null && type != 'transfer';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${_s(card['name'])} · ${items.length} items', style: muted),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(top: OewangSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            _s(item['name']),
                            if (_s(item['quantity']).isNotEmpty)
                              '${_s(item['quantity'])} ${_s(item['unit'])}'
                                  .trim(),
                          ].join(' · '),
                          style: body,
                        ),
                        link(
                          _s(item['category_name']).isEmpty
                              ? 'No category'
                              : _s(item['category_name']),
                          edit
                              ? () async {
                                  final c = await pickCategory(
                                    type,
                                    item['category_id'],
                                  );
                                  if (c != null) {
                                    await act(
                                      () => vm.setItemCategory(
                                        id,
                                        _s(item['id']),
                                        c.id,
                                      ),
                                    );
                                  }
                                }
                              : null,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _s(item['amount_formatted']),
                    style: OewangFonts.currency(
                      color: palette.foreground,
                      fontSize: OewangFonts.footnote,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: OewangSpacing.sm),
      padding: const EdgeInsets.all(OewangSpacing.md),
      decoration: BoxDecoration(
        color: palette.card,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(OewangRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            live.length == 1
                ? 'Saved 1 transaction'
                : 'Saved ${live.length} transactions',
            style: OewangFonts.sans(
              color: palette.foreground,
              fontSize: OewangFonts.callout,
              fontWeight: FontWeight.w600,
            ),
          ),
          for (final card in cards) ...[
            Divider(height: OewangSpacing.lg, color: palette.border),
            row(card),
          ],
          for (final card in live)
            if (card['items'] is List &&
                (card['items'] as List).isNotEmpty) ...[
              const SizedBox(height: OewangSpacing.md),
              itemsOf(card),
            ],
          if (total is String && total.isNotEmpty) ...[
            const SizedBox(height: OewangSpacing.md),
            Text('This month: $total', style: body),
          ],
        ],
      ),
    );
  }
}
