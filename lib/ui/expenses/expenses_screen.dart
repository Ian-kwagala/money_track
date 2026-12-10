import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/transaction.dart';
import '../../services/transaction_organizer.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../add_transaction/add_transaction_screen.dart';
import '../format/money_format.dart';
import '../home_shell.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state.dart';
import '../widgets/transaction_filter_sheet.dart';
import '../widgets/transaction_tile.dart';

/// Date period filter chips on the Transactions screen.
enum PeriodFilter { all, today, week, month }

/// Chip text for each period filter.
extension on PeriodFilter {
  String get label => switch (this) {
        PeriodFilter.all => 'All time',
        PeriodFilter.today => 'Today',
        PeriodFilter.week => 'Last 7 days',
        PeriodFilter.month => 'This month',
      };
}

/// Full, searchable list of every transaction, grouped by Day, Week, or Month
/// with value filters (type, category, wallet, and amount range).
/// Tapping a transaction opens it for editing or deleting.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  PeriodFilter _period = PeriodFilter.all;
  TransactionGroupBy _groupBy = TransactionGroupBy.day;
  TransactionFilter _filter = const TransactionFilter();

  /// Whether [d] falls in the selected period. "Last 7 days" is today plus
  /// the six days before; "This month" is the calendar month.
  bool _inPeriod(DateTime d, DateTime now) {
    switch (_period) {
      case PeriodFilter.all:
        return true;
      case PeriodFilter.today:
        return MoneyFormat.isSameDay(d, now);
      case PeriodFilter.week:
        return !d.isBefore(
          DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6)),
        );
      case PeriodFilter.month:
        return d.year == now.year && d.month == now.month;
    }
  }

  /// Opens the filter bottom sheet so the user can filter by type, category,
  /// wallet, or amount range.
  Future<void> _openFilterSheet(TrackerViewModel vm) async {
    final updated = await showTransactionFilterSheet(
      context: context,
      initialFilter: _filter,
      categories: vm.categories,
      wallets: vm.wallets,
      currencySymbol: vm.settings.currencySymbol,
    );
    if (updated != null && mounted) {
      setState(() => _filter = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final symbol = vm.settings.currencySymbol;
    final now = DateTime.now();

    // First apply period filter, then apply the shared TransactionOrganizer
    // filters (type, category, wallet, amount range, and search query).
    final periodMatches = vm.transactions
        .where((t) => _inPeriod(t.dateTime, now))
        .toList();

    final filtered = TransactionOrganizer.applyFilter(
      transactions: periodMatches,
      filter: _filter,
      categoryById: vm.categoryById,
      walletById: vm.walletById,
    );

    final spent = filtered
        .where((t) => t.type == TxType.expense)
        .fold<double>(0, (s, t) => s + t.amount);
    final received = filtered
        .where((t) => t.type == TxType.income)
        .fold<double>(0, (s, t) => s + t.amount);

    final groups = TransactionOrganizer.groupTransactions(
      transactions: filtered,
      groupBy: _groupBy,
      now: now,
    );

    final c = context.colors;
    final activeFilterCount = _filter.activeValueFilterCount;

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: PageHeader(
                title: 'Transactions',
                subtitle: '${filtered.length} shown · tap one to edit',
                back: false,
                extraActions: [
                  IconButton(
                    icon: const Icon(Icons.add, color: AppColors.primary),
                    tooltip: 'Add transaction or transfer',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AddTransactionScreen()),
                    ),
                  ),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Search bar + Filter button
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            onChanged: (v) =>
                                setState(() => _filter = _filter.copyWith(query: v)),
                            decoration: InputDecoration(
                              hintText: 'Search note, category, wallet or amount',
                              prefixIcon: const Icon(Icons.search),
                              isDense: true,
                              filled: true,
                              fillColor: c.muted,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(AppColors.radiusMd),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          key: const Key('expenses_filter_button'),
                          onTap: () => _openFilterSheet(vm),
                          borderRadius: BorderRadius.circular(AppColors.radiusMd),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: activeFilterCount > 0 ? c.primary : c.muted,
                              borderRadius: BorderRadius.circular(AppColors.radiusMd),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 16,
                                  color: activeFilterCount > 0
                                      ? Colors.white
                                      : c.textPrimary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  activeFilterCount > 0
                                      ? 'Filter ($activeFilterCount)'
                                      : 'Filter',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: activeFilterCount > 0
                                        ? Colors.white
                                        : c.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Quick type segmented control
                    SegmentedButton<TxType?>(
                      segments: const [
                        ButtonSegment(value: null, label: Text('All')),
                        ButtonSegment(value: TxType.expense, label: Text('Expenses')),
                        ButtonSegment(value: TxType.income, label: Text('Income')),
                        ButtonSegment(value: TxType.transfer, label: Text('Transfers')),
                      ],
                      selected: {_filter.type},
                      onSelectionChanged: (s) => setState(() {
                        final nextType = s.first;
                        _filter = nextType == null
                            ? _filter.copyWith(clearType: true)
                            : _filter.copyWith(type: nextType);
                      }),
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Period filter chips
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final p in PeriodFilter.values)
                          ChoiceChip(
                            label: Text(p.label),
                            selected: _period == p,
                            onSelected: (_) => setState(() => _period = p),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Day / Week / Month grouping selector
                    Row(
                      children: [
                        Text(
                          'Group by:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: c.mutedForeground,
                          ),
                        ),
                        const SizedBox(width: 8),
                        for (final g in TransactionGroupBy.values) ...[
                          ChoiceChip(
                            key: Key('expenses_group_${g.name}'),
                            label: Text(g.label),
                            selected: _groupBy == g,
                            onSelected: (_) => setState(() => _groupBy = g),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Spent ${MoneyFormat.money(spent, symbol: symbol)} · Received ${MoneyFormat.money(received, symbol: symbol)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.mutedForeground,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            if (groups.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: vm.transactions.isEmpty
                      ? 'No transactions yet'
                      : 'Nothing matches',
                  message: vm.transactions.isEmpty
                      ? 'Tap + on the home screen to add your first one.'
                      : 'Try a different search or filter.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: SliverList.list(
                  children: [
                    for (final group in groups) ...[
                      _GroupHeader(
                        label: group.label,
                        totalExpense: group.totalExpense,
                        totalIncome: group.totalIncome,
                        symbol: symbol,
                      ),
                      const SizedBox(height: 6),
                      Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppColors.radiusXl),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          child: Column(
                            children: [
                              for (final tx in group.items) TransactionTile(tx: tx),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Period label above each Day / Week / Month card, with expense & income totals.
class _GroupHeader extends StatelessWidget {
  final String label;
  final double totalExpense;
  final double totalIncome;
  final String symbol;

  const _GroupHeader({
    required this.label,
    required this.totalExpense,
    required this.totalIncome,
    required this.symbol,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
        const Spacer(),
        if (totalExpense > 0)
          Text(
            '-${MoneyFormat.money(totalExpense, symbol: symbol)}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: c.mutedForeground,
            ),
          ),
        if (totalIncome > 0) ...[
          if (totalExpense > 0) const SizedBox(width: 8),
          Text(
            '+${MoneyFormat.money(totalIncome, symbol: symbol)}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.income,
            ),
          ),
        ],
      ],
    );
  }
}
