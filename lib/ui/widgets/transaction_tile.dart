import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/transaction.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../add_transaction/add_transaction_screen.dart';
import '../format/money_format.dart';
import '../theme/app_theme.dart';
import 'category_avatar.dart';
import 'receipt_picker.dart';

/// One row in a transaction list: avatar, title, wallet and time, and the
/// signed amount.
///
/// Handles three shapes of record: one-sided transfers (goal/debt money or
/// a deleted wallet's leftovers), ordinary transfers ("MTN → Cash"), and
/// income/expenses (titled by note, else by category).
class TransactionTile extends StatelessWidget {
  final TxRecord tx;
  /// Defaults to opening the transaction for editing (where it can also be
  /// deleted), so every list of transactions behaves the same way.
  final VoidCallback? onTap;

  const TransactionTile({super.key, required this.tx, this.onTap});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final isTransfer = tx.type == TxType.transfer;
    final wallet = vm.walletById(tx.walletId);

    String title;
    String subtitle;
    Color avatarColor;
    if (tx.isOneSided) {
      final touched = vm.walletById(tx.oneSidedWalletId);
      title = tx.note.isNotEmpty ? tx.note : (tx.isOneSidedIn ? 'Money in' : 'Money out');
      subtitle = '${touched.name} · ${_when(tx.dateTime)}';
      avatarColor = AppColors.primary;
    } else if (isTransfer) {
      final toWallet = vm.walletById(tx.toWalletId ?? tx.walletId);
      title = '${wallet.name} → ${toWallet.name}';
      subtitle = _when(tx.dateTime);
      avatarColor = wallet.color != 0 ? Color(wallet.color) : AppTheme.accent;
    } else {
      final cat = vm.categoryById(tx.categoryId);
      title = tx.note.isNotEmpty
          ? tx.note
          : (cat?.name ?? (tx.type == TxType.income ? 'Income' : 'Expense'));
      subtitle = '${wallet.name} · ${_when(tx.dateTime)}';
      avatarColor = cat != null
          ? Color(cat.color)
          : (tx.type == TxType.income ? AppColors.income : AppTheme.primary);
    }

    // Money in is green with "+"; money out is red with "-"; transfers between
    // the user's own wallets are neutral and unsigned.
    final isIncoming = tx.isOneSided ? tx.isOneSidedIn : tx.type == TxType.income;
    final isOutgoing = tx.isOneSided ? !tx.isOneSidedIn : tx.type == TxType.expense;

    final amountColor = isIncoming
        ? AppColors.income
        : isOutgoing
            ? AppColors.danger
            : Theme.of(context).colorScheme.onSurfaceVariant;
    final amountSign = tx.isOneSided
        ? (tx.isOneSidedIn ? '+' : '-')
        : switch (tx.type) {
            TxType.income => '+',
            TxType.expense => '-',
            TxType.transfer => '',
          };
    final kindLabel = isIncoming
        ? 'Income'
        : isOutgoing
            ? 'Expense'
            : 'Transfer';
    final kindIcon = isIncoming
        ? Icons.call_received
        : isOutgoing
            ? Icons.call_made
            : Icons.swap_horiz;
    final kindBg = (isIncoming
            ? AppColors.income
            : isOutgoing
                ? AppColors.danger
                : Theme.of(context).colorScheme.onSurfaceVariant)
        .withValues(alpha: 0.12);

    return InkWell(
      onTap: onTap ??
          () => tx.isOneSided
              ? _showOneSidedInfo(context, vm)
              : Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AddTransactionScreen(edit: tx)),
                ),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            CategoryAvatar(
              icon: isTransfer
                  ? ''
                  : (vm.categoryById(tx.categoryId)?.icon ?? ''),
              color: avatarColor,
              fallback: _linkKind == 'goal'
                  ? Icons.savings_outlined
                  : _linkKind == 'debt'
                      ? Icons.handshake_outlined
                      : (isTransfer ? Icons.swap_horiz : null),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (tx.receiptPath != null && tx.receiptPath!.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          key: Key('receipt_badge_${tx.id}'),
                          onTap: () => ReceiptViewer.open(context, tx.receiptPath!),
                          borderRadius: BorderRadius.circular(6),
                          child: const Tooltip(
                            message: 'View attached receipt',
                            child: Icon(
                              Icons.receipt_long_outlined,
                              size: 14,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$amountSign${MoneyFormat.money(
                    tx.amount,
                    symbol: vm.settings.currencySymbol,
                  )}',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: amountColor,
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: kindBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(kindIcon, size: 11, color: amountColor),
                      const SizedBox(width: 3),
                      Text(
                        kindLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: amountColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // Quick Edit / Delete menu for ordinary transactions so users can
            // edit or remove an entry right from the list without guessing.
            if (!tx.isOneSided)
              PopupMenuButton<String>(
                key: Key('tx_menu_${tx.id}'),
                tooltip: 'Transaction actions',
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.more_vert,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                onSelected: (action) async {
                  if (action == 'edit') {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AddTransactionScreen(edit: tx),
                      ),
                    );
                  } else if (action == 'delete') {
                    await _confirmAndDelete(context, vm);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: 18),
                        SizedBox(width: 8),
                        Text('Edit'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                        SizedBox(width: 8),
                        Text('Delete', style: TextStyle(color: AppColors.danger)),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Confirms before deleting [tx], updates wallet balances through [vm],
  /// and notifies the user with a SnackBar.
  Future<void> _confirmAndDelete(BuildContext context, TrackerViewModel vm) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete transaction?'),
        content: const Text(
          'This transaction will be removed and your wallet balance updated. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await vm.deleteTransaction(tx.id);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction deleted')),
      );
    }
  }

  /// "goal", "debt" or null, from [TxRecord.linkId].
  String? get _linkKind => tx.linkId?.split(':').first;

  /// One-sided records are managed from their goal/debt (editing them here
  /// would get the two out of sync), so explain that instead of opening the
  /// normal editor. Leftovers from a deleted wallet can simply be deleted.
  Future<void> _showOneSidedInfo(BuildContext context, TrackerViewModel vm) async {
    final kind = _linkKind;
    final (message, route, routeLabel) = switch (kind) {
      'goal' => ('Money moved for a savings goal. Add or withdraw it from Goals.', '/goals', 'Open Goals'),
      'debt' => ('Money moved for a debt. Record repayments from Debts.', '/debts', 'Open Debts'),
      _ => ('The remaining side of a transfer with a wallet you deleted.', null, null),
    };
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tx.note.isNotEmpty ? tx.note : 'Transfer'),
        content: Text(message),
        actions: [
          if (route == null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              child: const Text('Delete'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          if (route != null)
            FilledButton(onPressed: () => Navigator.pop(ctx, 'open'), child: Text(routeLabel!)),
        ],
      ),
    );
    if (!context.mounted) return;
    if (action == 'open' && route != null) {
      Navigator.pushNamed(context, route);
    } else if (action == 'delete') {
      await vm.deleteTransaction(tx.id);
    }
  }

  /// Just the time for today ("2:05 PM"), otherwise date and time.
  static String _when(DateTime d) => MoneyFormat.isSameDay(d, DateTime.now())
      ? MoneyFormat.time(d)
      : '${MoneyFormat.shortDay(d)}, ${MoneyFormat.time(d)}';
}
