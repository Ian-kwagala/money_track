import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../models/frequency.dart';
import '../../models/transaction.dart';
import '../../models/wallet.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../theme/app_theme.dart';
import '../format/money_input.dart';
import '../widgets/action_button.dart';
import '../widgets/receipt_picker.dart';

/// The full transaction form: expense, income or transfer between two
/// wallets, with amount, category, wallet(s), note, date and time, receipt
/// and frequency.
///
/// Also the edit screen: pass [edit] to load an existing record. Saving then
/// overwrites it under the same ID, and a delete button appears.
/// Pass [draft] (for example when switching from Quick Add to the full form)
/// to pre-fill a new transaction without entering edit mode.
class AddTransactionScreen extends StatefulWidget {
  /// The record to edit, or null to add a new one.
  final TxRecord? edit;

  /// Optional pre-filled values for a new transaction (e.g. from QuickAddSheet).
  final TxRecord? draft;

  const AddTransactionScreen({super.key, this.edit, this.draft});

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  late final TextEditingController _amountCtrl;
  final _noteCtrl = TextEditingController();
  TxType _type = TxType.expense;
  String? _categoryId;
  String _walletId = '';
  String? _toWalletId;
  DateTime _dateTime = DateTime.now();
  String? _receiptPath;
  Frequency _frequency = Frequency.once;

  static const _frequencyOptions = [
    Frequency.once,
    Frequency.daily,
    Frequency.weekly,
    Frequency.biweekly,
    Frequency.monthly,
    Frequency.quarterly,
    Frequency.yearly,
    Frequency.random,
  ];

  @override
  void initState() {
    super.initState();
    final source = widget.edit ?? widget.draft;
    _amountCtrl = TextEditingController(
      text: source == null || source.amount <= 0 ? '' : _fmtAmount(source.amount),
    );
    if (source != null) {
      _type = source.type;
      _categoryId = source.categoryId.isEmpty ? null : source.categoryId;
      _walletId = source.walletId;
      _toWalletId = source.toWalletId;
      _dateTime = source.dateTime;
      _noteCtrl.text = source.note;
      _receiptPath = source.receiptPath;
      _frequency = source.frequency;
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _fmtAmount(double a) => MoneyInput.text(a, emptyIfZero: false);

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final theme = Theme.of(context);
    final symbol = vm.settings.currencySymbol;

    // Default wallets: "from" is the first wallet; "to" is the second (or
    // the first if there's only one, which the transfer UI then blocks).
    if (_walletId.isEmpty && vm.wallets.isNotEmpty) {
      _walletId = vm.wallets.first.id;
    }
    if (_toWalletId == null && vm.wallets.length > 1) {
      _toWalletId = vm.wallets[1].id;
    }
    if (_toWalletId == null && vm.wallets.isNotEmpty) {
      _toWalletId = vm.wallets.first.id;
    }

    // Transfers have no category.
    final categories = _type == TxType.income
        ? vm.incomeCategories
        : _type == TxType.expense
            ? vm.expenseCategories
            : <Category>[];

    final isTransfer = _type == TxType.transfer;

    // Default to the top-ranked (most used / most recent) category when none is selected.
    if (!isTransfer && _categoryId == null && categories.isNotEmpty) {
      _categoryId = categories.first.id;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
            '${widget.edit != null ? 'Edit' : 'Add'} ${isTransfer ? 'transfer' : _type == TxType.income ? 'income' : 'expense'}'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (widget.edit != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete transaction',
              onPressed: _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<TxType>(
                segments: const [
                  ButtonSegment(value: TxType.expense, label: Text('Expense')),
                  ButtonSegment(value: TxType.income, label: Text('Income')),
                  ButtonSegment(value: TxType.transfer, label: Text('Transfer')),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() {
                  _type = s.first;
                  _categoryId = null;
                }),
                showSelectedIcon: false,
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    symbol,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType: MoneyInput.keyboardType,
                      inputFormatters: MoneyInput.formatters,
                      autofocus: widget.edit == null,
                      style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
                      decoration: const InputDecoration(
                        hintText: '0.00',
                        border: InputBorder.none,
                        filled: false,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const Divider(height: 32),

              if (!isTransfer) ...[
                const _Label('CATEGORY'),
                const SizedBox(height: 10),
                if (categories.isEmpty)
                  const Text('No categories. Add some in Settings.')
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.85,
                    ),
                    itemCount: categories.length,
                    itemBuilder: (context, i) {
                      final cat = categories[i];
                      final selected = _categoryId == cat.id;
                      return InkWell(
                        onTap: () => setState(() => _categoryId = cat.id),
                        borderRadius: BorderRadius.circular(14),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: selected
                                    ? Color(cat.color)
                                    : Color(cat.color).withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                                border: selected
                                    ? Border.all(color: Color(cat.color), width: 2)
                                    : null,
                              ),
                              child: Icon(
                                cat.iconData,
                                color: selected ? Colors.white : Color(cat.color),
                                size: 22,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              cat.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 20),
              ],

              const _Label('WALLET'),
              const SizedBox(height: 10),
              if (isTransfer)
                vm.wallets.length < 2
                    ? Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.info_outline, color: AppColors.warning, size: 20),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'You need at least two wallets to make a transfer. Please add another wallet in Settings first.',
                                style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      )
                    : _WalletPair(
                        fromId: _walletId,
                        toId: _toWalletId ?? (vm.wallets.length > 1 ? vm.wallets[1].id : vm.wallets.first.id),
                        wallets: vm.wallets,
                        onFrom: (id) => setState(() => _walletId = id),
                        onTo: (id) => setState(() => _toWalletId = id),
                      )
              else
                _WalletChips(
                  wallets: vm.wallets,
                  selectedId: _walletId,
                  onSelect: (id) => setState(() => _walletId = id),
                ),
              const SizedBox(height: 20),

              const _Label('NOTE'),
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(hintText: 'e.g. Java House'),
              ),
              const SizedBox(height: 14),

              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _pickDateTime,
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(_fmtDateTime(_dateTime)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const _Label('RECEIPT PHOTO'),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ReceiptPicker(
                  path: _receiptPath,
                  onChanged: (p) => setState(() => _receiptPath = p),
                ),
              ),

              if (!isTransfer) ...[
                const SizedBox(height: 14),
                const _Label('HOW OFTEN'),
                const SizedBox(height: 10),
                DropdownButtonFormField<Frequency>(
                  initialValue: _frequency,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.repeat),
                    hintText: 'How often does this happen?',
                  ),
                  items: [
                    for (final f in _frequencyOptions)
                      DropdownMenuItem(value: f, child: Text(f.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _frequency = v);
                  },
                ),
              ],

              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ActionButton(
                  label: widget.edit != null
                      ? 'Save changes'
                      : (isTransfer ? 'Transfer' : 'Save'),
                  doneLabel: 'Saved',
                  icon: Icons.check,
                  onPressed: _save,
                  onDone: () {
                    if (mounted) Navigator.pop(context, true);
                  },
                ),
              ),
              // Explicit delete button in edit mode so removing a transaction
              // is easy to find alongside Save changes.
              if (widget.edit != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('edit_delete_transaction_button'),
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    label: const Text(
                      'Delete transaction',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Date picker, then time picker. Cancelling either keeps the old value.
  /// Dates up to a year ahead are allowed, for planned entries.
  Future<void> _pickDateTime() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateTime,
      firstDate: DateTime(2015),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    if (!mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dateTime),
    );
    if (time == null) return;
    if (!mounted) return;
    setState(() {
      _dateTime = DateTime(picked.year, picked.month, picked.day, time.hour, time.minute);
    });
  }

  /// True once saved; the button then shows its check and closes the screen.
  Future<bool> _save() async {
    final amount = double.tryParse(_amountCtrl.text.replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      _toast('Enter a valid amount');
      return false;
    }
    if (!isTransferLike && (_categoryId == null || _categoryId!.isEmpty)) {
      _toast('Pick a category');
      return false;
    }
    if (isTransferLike) {
      final vm = context.read<TrackerViewModel>();
      if (vm.wallets.length < 2 || _toWalletId == null || _toWalletId!.isEmpty) {
        _toast('Transfer requires at least 2 wallets');
        return false;
      }
      if (_walletId == _toWalletId) {
        _toast('Choose two different wallets');
        return false;
      }
    }
    try {
      final vm = context.read<TrackerViewModel>();
      final existing = widget.edit;
      // A fresh record replaces the old one (same ID when editing). linkId
      // isn't carried over: goal/debt records never open in this screen
      // (TransactionTile explains them instead).
      final tx = TxRecord(
        id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        type: _type,
        amount: amount,
        walletId: _walletId,
        toWalletId: isTransferLike ? _toWalletId : null,
        categoryId: isTransferLike ? '' : (_categoryId ?? ''),
        note: _noteCtrl.text.trim(),
        dateTime: _dateTime,
        receiptPath: _receiptPath,
        isRecurring: existing?.isRecurring,
        frequency: isTransferLike ? Frequency.once : _frequency,
      );
      if (existing != null) {
        await vm.updateTransaction(tx);
      } else {
        await vm.addTransaction(tx);
      }
      return true;
    } catch (e) {
      if (mounted) _toast('Error saving transaction: $e');
      return false;
    }
  }

  /// Edit mode only: deletes after confirming, then closes the screen.
  Future<void> _delete() async {
    final existing = widget.edit;
    if (existing == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete transaction?'),
        content: const Text('It will be removed and your wallet balance updated. This can’t be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<TrackerViewModel>().deleteTransaction(existing.id);
    if (mounted) Navigator.pop(context, true);
  }

  bool get isTransferLike => _type == TxType.transfer;

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _fmtDateTime(DateTime d) {
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year}  $h:$m';
  }
}

/// Small all-caps section heading ("CATEGORY", "WALLET"...).
class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5),
    );
  }
}

/// Single-wallet picker for income and expenses: one chip per wallet.
class _WalletChips extends StatelessWidget {
  final List<Wallet> wallets;
  final String selectedId;
  final ValueChanged<String> onSelect;

  const _WalletChips({
    required this.wallets,
    required this.selectedId,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final w in wallets)
          ChoiceChip(
            avatar: Icon(w.type.icon, size: 18),
            label: Text(w.name),
            selected: w.id == selectedId,
            onSelected: (_) => onSelect(w.id),
          ),
      ],
    );
  }
}

/// "From → To" pair of wallet dropdowns for transfers. Each menu is sized
/// to half the row (120-180 px).
class _WalletPair extends StatelessWidget {
  final String fromId;
  final String toId;
  final List<Wallet> wallets;
  final ValueChanged<String> onFrom;
  final ValueChanged<String> onTo;

  const _WalletPair({
    required this.fromId,
    required this.toId,
    required this.wallets,
    required this.onFrom,
    required this.onTo,
  });

  @override
  Widget build(BuildContext context) {
    Wallet walletOf(String id) =>
        wallets.firstWhere((w) => w.id == id, orElse: () => wallets.first);

    DropdownMenu<Wallet> menu(String selected, ValueChanged<String> cb, double menuWidth) {
      final sel = walletOf(selected);
      return DropdownMenu<Wallet>(
        width: menuWidth,
        initialSelection: sel,
        label: const Text('Wallet'),
        onSelected: (w) => cb(w!.id),
        dropdownMenuEntries: [
          for (final w in wallets)
            DropdownMenuEntry(value: w, label: w.name, leadingIcon: Icon(w.type.icon, size: 18)),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth - 28;
        final half = (available / 2).clamp(120.0, 180.0);
        return Row(
          children: [
            Expanded(child: menu(fromId, onFrom, half)),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Icon(Icons.arrow_forward, size: 18),
            ),
            Expanded(child: menu(toId, onTo, half)),
          ],
        );
      },
    );
  }
}