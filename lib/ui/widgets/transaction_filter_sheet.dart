import 'package:flutter/material.dart';

import '../../models/category.dart';
import '../../models/transaction.dart';
import '../../models/wallet.dart';
import '../../services/transaction_organizer.dart';
import '../format/money_input.dart';
import '../theme/app_theme.dart';

/// Opens a bottom sheet letting the user filter transactions by type,
/// category, wallet, and amount range.
///
/// Returns the updated [TransactionFilter] if the user taps Apply or Reset,
/// or null if the sheet is dismissed without applying.
Future<TransactionFilter?> showTransactionFilterSheet({
  required BuildContext context,
  required TransactionFilter initialFilter,
  required List<Category> categories,
  required List<Wallet> wallets,
  required String currencySymbol,
}) {
  return showModalBottomSheet<TransactionFilter>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _TransactionFilterSheet(
      initialFilter: initialFilter,
      categories: categories,
      wallets: wallets,
      currencySymbol: currencySymbol,
    ),
  );
}

class _TransactionFilterSheet extends StatefulWidget {
  final TransactionFilter initialFilter;
  final List<Category> categories;
  final List<Wallet> wallets;
  final String currencySymbol;

  const _TransactionFilterSheet({
    required this.initialFilter,
    required this.categories,
    required this.wallets,
    required this.currencySymbol,
  });

  @override
  State<_TransactionFilterSheet> createState() => _TransactionFilterSheetState();
}

class _TransactionFilterSheetState extends State<_TransactionFilterSheet> {
  TxType? _type;
  String? _categoryId;
  String? _walletId;
  late final TextEditingController _minCtrl;
  late final TextEditingController _maxCtrl;

  @override
  void initState() {
    super.initState();
    _type = widget.initialFilter.type;
    _categoryId = widget.initialFilter.categoryId;
    _walletId = widget.initialFilter.walletId;
    _minCtrl = TextEditingController(
      text: widget.initialFilter.minAmount == null
          ? ''
          : MoneyInput.text(widget.initialFilter.minAmount!),
    );
    _maxCtrl = TextEditingController(
      text: widget.initialFilter.maxAmount == null
          ? ''
          : MoneyInput.text(widget.initialFilter.maxAmount!),
    );
  }

  @override
  void dispose() {
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  /// Categories matching the selected type (or all categories if type is All).
  List<Category> get _visibleCategories {
    if (_type == TxType.transfer) return const [];
    if (_type == null) return widget.categories;
    return widget.categories.where((c) => c.type == _type).toList();
  }

  double? _parseAmount(String text) {
    final clean = text.trim().replaceAll(',', '');
    if (clean.isEmpty) return null;
    final parsed = double.tryParse(clean);
    if (parsed == null || parsed < 0) return null;
    return parsed;
  }

  void _apply() {
    var minVal = _parseAmount(_minCtrl.text);
    var maxVal = _parseAmount(_maxCtrl.text);
    // Swap if user accidentally typed min > max so the range still works.
    if (minVal != null && maxVal != null && minVal > maxVal) {
      final tmp = minVal;
      minVal = maxVal;
      maxVal = tmp;
    }

    Navigator.pop(
      context,
      TransactionFilter(
        query: widget.initialFilter.query,
        type: _type,
        categoryId: _type == TxType.transfer ? null : _categoryId,
        walletId: _walletId,
        minAmount: minVal,
        maxAmount: maxVal,
      ),
    );
  }

  void _reset() {
    Navigator.pop(context, widget.initialFilter.clearValueFilters());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final visibleCats = _visibleCategories;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  'Filter transactions',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                const Spacer(),
                TextButton(
                  key: const Key('filter_reset_button'),
                  onPressed: _reset,
                  child: const Text('Reset'),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Type selector
            _SectionLabel('TYPE'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: _type == null,
                  onSelected: (_) => setState(() => _type = null),
                ),
                ChoiceChip(
                  key: const Key('filter_type_expense'),
                  label: const Text('Expenses'),
                  selected: _type == TxType.expense,
                  onSelected: (_) => setState(() {
                    _type = TxType.expense;
                    if (_categoryId != null &&
                        !_visibleCategories.any((cat) => cat.id == _categoryId)) {
                      _categoryId = null;
                    }
                  }),
                ),
                ChoiceChip(
                  key: const Key('filter_type_income'),
                  label: const Text('Income'),
                  selected: _type == TxType.income,
                  onSelected: (_) => setState(() {
                    _type = TxType.income;
                    if (_categoryId != null &&
                        !_visibleCategories.any((cat) => cat.id == _categoryId)) {
                      _categoryId = null;
                    }
                  }),
                ),
                ChoiceChip(
                  key: const Key('filter_type_transfer'),
                  label: const Text('Transfers'),
                  selected: _type == TxType.transfer,
                  onSelected: (_) => setState(() {
                    _type = TxType.transfer;
                    _categoryId = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Category selector (hidden for transfers, which have no category)
            if (visibleCats.isNotEmpty) ...[
              _SectionLabel('CATEGORY'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All categories'),
                    selected: _categoryId == null,
                    onSelected: (_) => setState(() => _categoryId = null),
                  ),
                  for (final cat in visibleCats)
                    ChoiceChip(
                      label: Text(cat.name),
                      selected: _categoryId == cat.id,
                      onSelected: (_) => setState(() => _categoryId = cat.id),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],

            // Wallet selector
            if (widget.wallets.isNotEmpty) ...[
              _SectionLabel('WALLET'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All wallets'),
                    selected: _walletId == null,
                    onSelected: (_) => setState(() => _walletId = null),
                  ),
                  for (final w in widget.wallets)
                    ChoiceChip(
                      label: Text(w.name),
                      selected: _walletId == w.id,
                      onSelected: (_) => setState(() => _walletId = w.id),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],

            // Amount range inputs
            _SectionLabel('AMOUNT RANGE (${widget.currencySymbol})'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('filter_min_amount'),
                    controller: _minCtrl,
                    keyboardType: MoneyInput.keyboardType,
                    inputFormatters: MoneyInput.formatters,
                    decoration: const InputDecoration(
                      labelText: 'Min amount',
                      hintText: 'e.g. 5,000',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const Key('filter_max_amount'),
                    controller: _maxCtrl,
                    keyboardType: MoneyInput.keyboardType,
                    inputFormatters: MoneyInput.formatters,
                    decoration: const InputDecoration(
                      labelText: 'Max amount',
                      hintText: 'e.g. 100,000',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),

            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('filter_apply_button'),
                onPressed: _apply,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Apply filters',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
        color: context.colors.mutedForeground,
      ),
    );
  }
}
