import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/bill.dart';
import '../../models/budget.dart';
import '../../models/category.dart';
import '../../models/debt.dart';
import '../../models/frequency.dart';
import '../../models/transaction.dart';
import '../../services/transaction_organizer.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../add_transaction/add_transaction_screen.dart';
import '../dashboard/monthly_budget_card.dart';
import '../format/money_format.dart';
import '../format/money_input.dart';
import '../home_shell.dart';
import '../theme/app_theme.dart';
import '../widgets/empty_state.dart';
import '../widgets/transaction_filter_sheet.dart';
import '../widgets/transaction_tile.dart';

enum _BudgetsSection {
  all('All'),
  budgets('Budgets'),
  history('History'),
  debtsAndBills('Debts & Bills');

  const _BudgetsSection(this.label);
  final String label;
}

enum _HistoryPeriod {
  all('All time'),
  today('Today'),
  week('Last 7 days'),
  month('This month');

  const _HistoryPeriod(this.label);
  final String label;
}

/// The Budgets tab: comprehensive financial hub combining:
/// - Monthly spending limit & category budgets (Daily / Weekly / Monthly).
/// - Debts payment status (`You owe` / `Owed to you`, due & overdue state).
/// - Upcoming bills, daily spend & saving plans summary (formerly on Home).
/// - Full searchable, filterable, groupable Transaction History.
class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({super.key});

  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> {
  _BudgetsSection _section = _BudgetsSection.all;
  Frequency? _budgetFrequencyFilter;

  // Full transaction history controls
  _HistoryPeriod _historyPeriod = _HistoryPeriod.all;
  TransactionGroupBy _groupBy = TransactionGroupBy.day;
  TransactionFilter _txFilter = const TransactionFilter();
  final TextEditingController _searchCtrl = TextEditingController();

  static const _budgetTabs = <(String, Frequency?)>[
    ('All', null),
    ('Daily', Frequency.daily),
    ('Weekly', Frequency.weekly),
    ('Monthly', Frequency.monthly),
  ];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _inHistoryPeriod(DateTime d, DateTime now) {
    switch (_historyPeriod) {
      case _HistoryPeriod.all:
        return true;
      case _HistoryPeriod.today:
        return MoneyFormat.isSameDay(d, now);
      case _HistoryPeriod.week:
        return !d.isBefore(
          DateTime(now.year, now.month, now.day)
              .subtract(const Duration(days: 6)),
        );
      case _HistoryPeriod.month:
        return d.year == now.year && d.month == now.month;
    }
  }

  Future<void> _openFilterSheet(TrackerViewModel vm) async {
    final updated = await showTransactionFilterSheet(
      context: context,
      initialFilter: _txFilter,
      categories: vm.categories,
      wallets: vm.wallets,
      currencySymbol: vm.settings.currencySymbol,
    );
    if (updated != null && mounted) {
      setState(() => _txFilter = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final c = context.colors;
    final symbol = vm.settings.currencySymbol;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final monthStart = DateTime(now.year, now.month, 1);

    // Budget calculations
    final budgetedCategoryIds = vm.budgets.map((b) => b.categoryId).toSet();
    double spentBudgeted = 0;
    if (vm.hasCustomMonthlyLimit) {
      spentBudgeted = vm.spentTotal(monthStart, now);
    } else {
      for (final cid in budgetedCategoryIds) {
        spentBudgeted += vm.spentByCategory(monthStart, now, cid);
      }
    }
    final spentThisMonth = vm.spentTotal(monthStart, now);
    final spentToday = vm.spentTotal(todayStart, now);
    final totalBudget = vm.effectiveMonthlyLimit;
    final overallPct = totalBudget > 0 ? spentBudgeted / totalBudget : 0.0;
    final isOver = totalBudget > 0 && spentBudgeted > totalBudget;
    final diff = (totalBudget - spentBudgeted).abs();
    final visibleBudgets = _budgetFrequencyFilter == null
        ? vm.budgets
        : vm.budgets.where((b) => b.frequency == _budgetFrequencyFilter).toList();

    // Debts payment status calculations
    final openDebts = vm.debts.where((d) => !d.isSettled).toList();
    final iOwe = openDebts
        .where((d) => d.direction == DebtDirection.owedByMe)
        .fold<double>(0, (s, d) => s + d.amount);
    final owedToMe = openDebts
        .where((d) => d.direction == DebtDirection.owedToMe)
        .fold<double>(0, (s, d) => s + d.amount);
    final sortedDebts = [...vm.debts]..sort((a, b) {
        if (a.isSettled != b.isSettled) return a.isSettled ? 1 : -1;
        if (a.dueDate == null && b.dueDate == null) {
          return b.createdAt.compareTo(a.createdAt);
        }
        if (a.dueDate == null) return 1;
        if (b.dueDate == null) return -1;
        return a.dueDate!.compareTo(b.dueDate!);
      });

    // Upcoming bills & saving plans snapshot (formerly on Home)
    final upcomingBills = vm.bills.where((b) => b.isDueWithin(7)).toList()
      ..sort((a, b) => a.nextDueDate.compareTo(b.nextDueDate));
    final totalSavedGoals =
        vm.savingsGoals.fold<double>(0, (s, g) => s + g.currentAmount);
    final totalTargetGoals =
        vm.savingsGoals.fold<double>(0, (s, g) => s + g.targetAmount);

    // Full transaction history filtering & grouping (no 5-item cap)
    final periodTxs = vm.transactions
        .where((t) => _inHistoryPeriod(t.dateTime, now))
        .toList();
    final filteredTxs = TransactionOrganizer.applyFilter(
      transactions: periodTxs,
      filter: _txFilter,
      categoryById: vm.categoryById,
      walletById: vm.walletById,
    );
    final historySpent = filteredTxs
        .where((t) => t.type == TxType.expense)
        .fold<double>(0, (s, t) => s + t.amount);
    final historyReceived = filteredTxs
        .where((t) => t.type == TxType.income)
        .fold<double>(0, (s, t) => s + t.amount);
    final historyGroups = TransactionOrganizer.groupTransactions(
      transactions: filteredTxs,
      groupBy: _groupBy,
      now: now,
    );

    final showBudgets =
        _section == _BudgetsSection.all || _section == _BudgetsSection.budgets;
    final showDebtsAndBills = _section == _BudgetsSection.all ||
        _section == _BudgetsSection.debtsAndBills;
    final showHistory =
        _section == _BudgetsSection.all || _section == _BudgetsSection.history;

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: PageHeader(
                title: 'Budgets & Records',
                subtitle: '${_monthName(now.month)} ${now.year}',
                back: false,
              ),
            ),

            // Section switcher: All | Budgets | History | Debts & Bills
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final s in _BudgetsSection.values) ...[
                        _SectionChip(
                          label: s.label,
                          selected: _section == s,
                          onTap: () => setState(() => _section = s),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ---------------------------------------------------------
                    // 1. Budgets & Monthly Spending Limit
                    // ---------------------------------------------------------
                    if (showBudgets) ...[
                      MonthlyBudgetCard(
                        spent: spentThisMonth,
                        limit: totalBudget,
                        hasCustomLimit: vm.hasCustomMonthlyLimit,
                        symbol: symbol,
                        onSaveLimit: (limit) => vm.setMonthlySpendingLimit(limit),
                      ),
                      const SizedBox(height: 12),

                      // Overall category budgets card
                      Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppColors.radiusXl),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Spent of budget',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: c.mutedForeground,
                                ),
                              ),
                              const SizedBox(height: 6),
                              RichText(
                                text: TextSpan(
                                  children: [
                                    TextSpan(
                                      text: MoneyFormat.money(
                                        spentBudgeted,
                                        symbol: symbol,
                                      ),
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                    TextSpan(
                                      text:
                                          ' / ${MoneyFormat.money(totalBudget, symbol: symbol)}',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: c.mutedForeground,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: overallPct.clamp(0.0, 1.0),
                                  minHeight: 8,
                                  backgroundColor: c.border,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    overallPct >= 1
                                        ? AppColors.danger
                                        : overallPct >= 0.8
                                            ? AppColors.warning
                                            : c.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                totalBudget <= 0
                                    ? 'No budget limit set yet'
                                    : isOver
                                        ? '${MoneyFormat.money(diff, symbol: symbol)} over budget'
                                        : '${MoneyFormat.money(diff, symbol: symbol)} still available',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: totalBudget <= 0
                                      ? c.mutedForeground
                                      : isOver
                                          ? AppColors.danger
                                          : c.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      if (vm.budgets.isEmpty)
                        Card(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppColors.radiusXl),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 24,
                              horizontal: 20,
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 42,
                                  color: c.mutedForeground.withValues(alpha: 0.6),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No category budgets yet',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Set spending limits for individual categories to stay on track.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.mutedForeground,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: () => _addBudgetDialog(context, vm),
                                  icon: const Icon(Icons.add, size: 18),
                                  label: const Text('Add Budget'),
                                ),
                              ],
                            ),
                          ),
                        )
                      else ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Category budgets',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _addBudgetDialog(context, vm),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text(
                                'Add budget',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final tab in _budgetTabs) ...[
                                _FrequencyTab(
                                  label: tab.$1,
                                  selected: _budgetFrequencyFilter == tab.$2,
                                  onTap: () => setState(
                                    () => _budgetFrequencyFilter = tab.$2,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (visibleBudgets.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: Text(
                                'No ${_budgetTabs.firstWhere((t) => t.$2 == _budgetFrequencyFilter).$1.toLowerCase()} budgets yet',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c.mutedForeground,
                                ),
                              ),
                            ),
                          )
                        else
                          ...visibleBudgets.map((b) {
                            final cat = vm.categoryById(b.categoryId);
                            if (cat == null) return const SizedBox.shrink();
                            final (periodStart, periodEnd) = b.periodFor(now);
                            final spent = vm.spentByCategory(
                              periodStart,
                              periodEnd,
                              b.categoryId,
                            );
                            return _BudgetTile(
                              category: cat,
                              budget: b,
                              spent: spent,
                              symbol: symbol,
                              onEdit: () => _editBudgetDialog(
                                context,
                                vm,
                                category: cat,
                                existing: b,
                              ),
                              onDelete: () => _confirmDeleteBudget(
                                context,
                                vm,
                                b,
                                cat.name,
                              ),
                            );
                          }),
                      ],
                      const SizedBox(height: 16),
                    ],

                    // ---------------------------------------------------------
                    // 2. Debts Payment Status, Upcoming Bills & Quick Overview
                    // ---------------------------------------------------------
                    if (showDebtsAndBills) ...[
                      _DebtsStatusSection(
                        debts: sortedDebts,
                        openCount: openDebts.length,
                        iOwe: iOwe,
                        owedToMe: owedToMe,
                        symbol: symbol,
                        onOpenDebts: () =>
                            Navigator.pushNamed(context, '/debts'),
                      ),
                      const SizedBox(height: 16),

                      if (upcomingBills.isNotEmpty) ...[
                        _UpcomingBillsCard(
                          bills: upcomingBills,
                          symbol: symbol,
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Daily spend & Saving plans summary cards (formerly on Home)
                      Row(
                        children: [
                          Expanded(
                            child: _OverviewMiniCard(
                              icon: Icons.today_outlined,
                              color: AppColors.danger,
                              title: 'Today spend',
                              value: MoneyFormat.money(spentToday, symbol: symbol),
                              subtitle: vm.dailyTarget > 0
                                  ? 'Target ${MoneyFormat.compact(vm.dailyTarget, symbol: symbol)}/day'
                                  : 'Tap for daily view',
                              onTap: () =>
                                  Navigator.pushNamed(context, '/daily'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _OverviewMiniCard(
                              icon: Icons.flag_outlined,
                              color: c.primary,
                              title: 'Saving plans',
                              value: MoneyFormat.money(
                                totalSavedGoals,
                                symbol: symbol,
                              ),
                              subtitle: vm.savingsGoals.isEmpty
                                  ? 'No plans yet'
                                  : '${vm.savingsGoals.length} plans · ${MoneyFormat.compact(totalTargetGoals, symbol: symbol)}',
                              onTap: () =>
                                  Navigator.pushNamed(context, '/goals'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Shortcuts strip for secondary screens
                      _SecondaryShortcutsRow(),
                      const SizedBox(height: 20),
                    ],

                    // ---------------------------------------------------------
                    // 3. Full Transaction History (Search, Filter, Grouped)
                    // ---------------------------------------------------------
                    if (showHistory) ...[
                      _FullTransactionHistorySection(
                        vm: vm,
                        symbol: symbol,
                        totalCount: vm.transactions.length,
                        filteredCount: filteredTxs.length,
                        received: historyReceived,
                        spent: historySpent,
                        period: _historyPeriod,
                        onPeriodChanged: (p) =>
                            setState(() => _historyPeriod = p),
                        groupBy: _groupBy,
                        onGroupByChanged: (g) => setState(() => _groupBy = g),
                        filter: _txFilter,
                        onFilterChanged: (f) => setState(() => _txFilter = f),
                        onOpenFilters: () => _openFilterSheet(vm),
                        searchController: _searchCtrl,
                        onSearchChanged: (v) => setState(
                          () => _txFilter = _txFilter.copyWith(query: v),
                        ),
                        onClearSearch: () {
                          _searchCtrl.clear();
                          setState(
                            () => _txFilter = _txFilter.copyWith(query: ''),
                          );
                        },
                        onClearAllFilters: () {
                          _searchCtrl.clear();
                          setState(() {
                            _txFilter = const TransactionFilter();
                            _historyPeriod = _HistoryPeriod.all;
                          });
                        },
                        groups: historyGroups,
                        onAddTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AddTransactionScreen(),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 100),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _monthName(int m) => const [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ][m - 1];

  Future<void> _addBudgetDialog(BuildContext context, TrackerViewModel vm) async {
    final budgetedCategoryIds = vm.budgets.map((b) => b.categoryId).toSet();
    final availableCategories = vm.expenseCategories
        .where((c) => !budgetedCategoryIds.contains(c.id))
        .toList();

    if (availableCategories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All expense categories already have a budget.'),
        ),
      );
      return;
    }

    Category selectedCat = availableCategories.first;
    Frequency frequency = Frequency.monthly;
    final controller = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Category Budget'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<Category>(
                initialValue: selectedCat,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in availableCategories)
                    DropdownMenuItem(
                      value: c,
                      child: Row(
                        children: [
                          Icon(c.iconData, color: Color(c.color), size: 18),
                          const SizedBox(width: 8),
                          Text(c.name),
                        ],
                      ),
                    ),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => selectedCat = val);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<Frequency>(
                initialValue: frequency,
                decoration: const InputDecoration(labelText: 'Resets'),
                items: const [
                  DropdownMenuItem(
                    value: Frequency.daily,
                    child: Text('Daily'),
                  ),
                  DropdownMenuItem(
                    value: Frequency.weekly,
                    child: Text('Weekly'),
                  ),
                  DropdownMenuItem(
                    value: Frequency.monthly,
                    child: Text('Monthly'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => frequency = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: MoneyInput.keyboardType,
                inputFormatters: MoneyInput.formatters,
                decoration: InputDecoration(
                  labelText: '${frequency.label} limit (${vm.settings.currencySymbol})',
                  hintText: 'e.g. 200000',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(controller.text.replaceAll(',', ''));
                if (v == null || v <= 0) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final v = double.tryParse(controller.text.replaceAll(',', ''));
      if (v != null && v > 0) {
        final now = DateTime.now();
        final start = DateTime(now.year, now.month, 1);
        final budget = Budget(
          id: 'budget_${selectedCat.id}_${start.millisecondsSinceEpoch}',
          categoryId: selectedCat.id,
          amount: v,
          periodStart: start,
          frequency: frequency,
        );
        await vm.upsertBudget(budget);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Budget created for ${selectedCat.name}')),
          );
        }
      }
    }
  }

  Future<void> _confirmDeleteBudget(
    BuildContext context,
    TrackerViewModel vm,
    Budget budget,
    String categoryName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete budget for $categoryName?'),
        content: const Text(
          'This will remove the monthly budget limit for this category. Recorded transactions will not be deleted.',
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
    if (confirmed == true) {
      await vm.deleteBudget(budget.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Budget deleted')),
        );
      }
    }
  }

  Future<void> _editBudgetDialog(
    BuildContext context,
    TrackerViewModel vm, {
    required Category category,
    Budget? existing,
  }) async {
    final controller = TextEditingController(
      text: existing == null ? '' : MoneyInput.text(existing.amount),
    );
    Frequency frequency = existing?.frequency ?? Frequency.monthly;
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Budget for ${category.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<Frequency>(
                initialValue: frequency,
                decoration: const InputDecoration(labelText: 'Resets'),
                items: const [
                  DropdownMenuItem(
                    value: Frequency.daily,
                    child: Text('Daily'),
                  ),
                  DropdownMenuItem(
                    value: Frequency.weekly,
                    child: Text('Weekly'),
                  ),
                  DropdownMenuItem(
                    value: Frequency.monthly,
                    child: Text('Monthly'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => frequency = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: MoneyInput.keyboardType,
                inputFormatters: MoneyInput.formatters,
                decoration: InputDecoration(
                  labelText: '${frequency.label} limit',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(controller.text.replaceAll(',', ''));
                Navigator.pop(ctx, v);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == null || result <= 0) return;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    final budget = Budget(
      id: existing?.id ?? 'budget_${category.id}_${start.millisecondsSinceEpoch}',
      categoryId: category.id,
      amount: result,
      periodStart: start,
      frequency: frequency,
    );
    await vm.upsertBudget(budget);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Budget saved')),
      );
    }
  }
}

class _SectionChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SectionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.primary : c.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.primary : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Debts payment status summary and per-debt status cards.
class _DebtsStatusSection extends StatelessWidget {
  final List<Debt> debts;
  final int openCount;
  final double iOwe;
  final double owedToMe;
  final String symbol;
  final VoidCallback onOpenDebts;

  const _DebtsStatusSection({
    required this.debts,
    required this.openCount,
    required this.iOwe,
    required this.owedToMe,
    required this.symbol,
    required this.onOpenDebts,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final now = DateTime.now();
    final todayMidnight = DateTime(now.year, now.month, now.day);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Debts payment status',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: onOpenDebts,
              icon: const Icon(Icons.open_in_new_rounded, size: 14),
              label: Text(
                openCount > 0 ? 'Manage ($openCount open)' : 'Manage debts',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _DebtSummaryTile(
                label: 'You owe',
                amount: MoneyFormat.money(iOwe, symbol: symbol),
                color: iOwe > 0 ? AppColors.danger : c.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _DebtSummaryTile(
                label: 'Owed to you',
                amount: MoneyFormat.money(owedToMe, symbol: symbol),
                color: owedToMe > 0 ? AppColors.success : c.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (debts.isEmpty)
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppColors.radiusXl),
            ),
            child: InkWell(
              onTap: onOpenDebts,
              borderRadius: BorderRadius.circular(AppColors.radiusXl),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.handshake_outlined,
                      color: c.mutedForeground,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'No debts recorded. Tap to track money owed or lent.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: c.mutedForeground,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: c.mutedForeground,
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppColors.radiusXl),
            ),
            child: Column(
              children: [
                for (var i = 0; i < debts.take(5).length; i++) ...[
                  _DebtPaymentRow(
                    debt: debts[i],
                    todayMidnight: todayMidnight,
                    symbol: symbol,
                    onTap: onOpenDebts,
                  ),
                  if (i < debts.take(5).length - 1)
                    Divider(height: 1, indent: 60, color: c.divider),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _DebtSummaryTile extends StatelessWidget {
  final String label;
  final String amount;
  final Color color;

  const _DebtSummaryTile({
    required this.label,
    required this.amount,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: c.mutedForeground,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amount,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DebtPaymentRow extends StatelessWidget {
  final Debt debt;
  final DateTime todayMidnight;
  final String symbol;
  final VoidCallback onTap;

  const _DebtPaymentRow({
    required this.debt,
    required this.todayMidnight,
    required this.symbol,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final iOwe = debt.direction == DebtDirection.owedByMe;
    final accent = iOwe ? AppColors.danger : AppColors.success;
    final overdue = !debt.isSettled &&
        debt.dueDate != null &&
        debt.dueDate!.isBefore(todayMidnight);

    final String statusLabel;
    final Color statusColor;
    if (debt.isSettled) {
      statusLabel = 'Paid / Settled';
      statusColor = AppColors.success;
    } else if (debt.dueDate == null) {
      statusLabel = 'Pending · No due date';
      statusColor = c.mutedForeground;
    } else if (overdue) {
      statusLabel = 'Overdue since ${DateFormat('d MMM').format(debt.dueDate!)}';
      statusColor = AppColors.danger;
    } else {
      statusLabel = 'Due ${DateFormat('d MMM yyyy').format(debt.dueDate!)}';
      statusColor = AppColors.warning;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppColors.radiusXl),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: (debt.isSettled ? AppColors.success : accent)
                    .withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                debt.isSettled
                    ? Icons.check_circle_outline
                    : (iOwe ? Icons.call_made : Icons.call_received),
                size: 18,
                color: debt.isSettled ? AppColors.success : accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${debt.counterparty} · ${iOwe ? 'You owe' : 'Owes you'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              MoneyFormat.money(debt.amount, symbol: symbol),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: debt.isSettled ? c.mutedForeground : accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpcomingBillsCard extends StatelessWidget {
  final List<Bill> bills;
  final String symbol;

  const _UpcomingBillsCard({required this.bills, required this.symbol});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
        onTap: () => Navigator.pushNamed(context, '/recurring'),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Upcoming bills',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Icon(Icons.chevron_right, size: 18, color: c.mutedForeground),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < bills.length; i++) ...[
                _UpcomingBillRow(bill: bills[i], symbol: symbol),
                if (i != bills.length - 1)
                  Divider(height: 16, color: c.divider),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _UpcomingBillRow extends StatelessWidget {
  final Bill bill;
  final String symbol;

  const _UpcomingBillRow({required this.bill, required this.symbol});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final overdue = bill.isOverdue;
    final days = bill.daysUntilDue;
    final color = overdue
        ? AppColors.danger
        : (days <= 3 ? AppColors.warning : c.primary);
    final label = overdue
        ? 'Overdue by ${-days} day${-days == 1 ? '' : 's'}'
        : days == 0
            ? 'Due today'
            : 'Due in $days day${days == 1 ? '' : 's'}';

    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            overdue ? Icons.error_outline : Icons.event_outlined,
            color: color,
            size: 16,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                bill.name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
        Text(
          MoneyFormat.money(bill.amount, symbol: symbol),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _OverviewMiniCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final String subtitle;
  final VoidCallback onTap;

  const _OverviewMiniCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: c.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: c.mutedForeground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecondaryShortcutsRow extends StatelessWidget {
  static const _items = [
    ('Bills', Icons.receipt_long_outlined, '/recurring'),
    ('Debts', Icons.handshake_outlined, '/debts'),
    ('Goals', Icons.flag_outlined, '/goals'),
    ('Categories', Icons.category_outlined, '/categories'),
    ('Auto-capture', Icons.sms_outlined, '/capture'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < _items.length; i++) ...[
            InkWell(
              onTap: () => Navigator.pushNamed(context, _items[i].$3),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_items[i].$2, size: 15, color: c.primary),
                    const SizedBox(width: 6),
                    Text(
                      _items[i].$1,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < _items.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// Full searchable, filterable, and groupable transaction history on Budgets.
class _FullTransactionHistorySection extends StatelessWidget {
  final TrackerViewModel vm;
  final String symbol;
  final int totalCount;
  final int filteredCount;
  final double received;
  final double spent;
  final _HistoryPeriod period;
  final ValueChanged<_HistoryPeriod> onPeriodChanged;
  final TransactionGroupBy groupBy;
  final ValueChanged<TransactionGroupBy> onGroupByChanged;
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onFilterChanged;
  final VoidCallback onOpenFilters;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onClearAllFilters;
  final List<TransactionGroup> groups;
  final VoidCallback onAddTap;

  const _FullTransactionHistorySection({
    required this.vm,
    required this.symbol,
    required this.totalCount,
    required this.filteredCount,
    required this.received,
    required this.spent,
    required this.period,
    required this.onPeriodChanged,
    required this.groupBy,
    required this.onGroupByChanged,
    required this.filter,
    required this.onFilterChanged,
    required this.onOpenFilters,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onClearAllFilters,
    required this.groups,
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final activeFilterCount = filter.activeValueFilterCount;
    final isSearching = filter.query.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Full transaction history',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    '$filteredCount of $totalCount transactions · tap one to edit',
                    style: TextStyle(fontSize: 11, color: c.mutedForeground),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: onAddTap,
              icon: const Icon(Icons.add_circle_outline, size: 16),
              label: const Text('Add'),
              style: TextButton.styleFrom(
                foregroundColor: c.primary,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Period chips (All time / Today / Last 7 days / This month)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final p in _HistoryPeriod.values) ...[
                _FrequencyTab(
                  label: p.label,
                  selected: period == p,
                  onTap: () => onPeriodChanged(p),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Search + Filter
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: searchController,
                onChanged: onSearchChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search note, category, wallet or amount...',
                  hintStyle: TextStyle(fontSize: 12, color: c.mutedForeground),
                  prefixIcon: Icon(
                    Icons.search,
                    size: 18,
                    color: c.mutedForeground,
                  ),
                  suffixIcon: isSearching
                      ? IconButton(
                          icon: Icon(
                            Icons.close,
                            size: 18,
                            color: c.mutedForeground,
                          ),
                          onPressed: onClearSearch,
                        )
                      : null,
                  filled: true,
                  fillColor: c.card,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppColors.radiusLg),
                    borderSide: BorderSide(color: c.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppColors.radiusLg),
                    borderSide: BorderSide(color: c.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppColors.radiusLg),
                    borderSide: BorderSide(color: c.primary, width: 1.5),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: onOpenFilters,
              borderRadius: BorderRadius.circular(AppColors.radiusLg),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: activeFilterCount > 0 ? c.primary : c.card,
                  borderRadius: BorderRadius.circular(AppColors.radiusLg),
                  border: Border.all(
                    color: activeFilterCount > 0 ? c.primary : c.border,
                  ),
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

        // Group by + filtered totals summary
        Row(
          children: [
            Text(
              'Group by:',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: c.mutedForeground,
              ),
            ),
            const SizedBox(width: 8),
            for (final option in TransactionGroupBy.values) ...[
              ChoiceChip(
                label: Text(
                  option.label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                selected: groupBy == option,
                onSelected: (_) => onGroupByChanged(option),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              const SizedBox(width: 6),
            ],
          ],
        ),

        if (filteredCount > 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(AppColors.radiusLg),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'In: +${MoneyFormat.money(received, symbol: symbol)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.income,
                    ),
                  ),
                ),
                Text(
                  'Out: -${MoneyFormat.money(spent, symbol: symbol)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],

        if (activeFilterCount > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (filter.type != null)
                InputChip(
                  label: Text(
                    filter.type == TxType.expense
                        ? 'Expenses'
                        : filter.type == TxType.income
                            ? 'Income'
                            : 'Transfers',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onDeleted: () =>
                      onFilterChanged(filter.copyWith(clearType: true)),
                  visualDensity: VisualDensity.compact,
                ),
              if (filter.categoryId != null)
                InputChip(
                  label: Text(
                    vm.categoryById(filter.categoryId!)?.name ?? 'Category',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onDeleted: () =>
                      onFilterChanged(filter.copyWith(clearCategory: true)),
                  visualDensity: VisualDensity.compact,
                ),
              if (filter.walletId != null)
                InputChip(
                  label: Text(
                    vm.walletById(filter.walletId!).name,
                    style: const TextStyle(fontSize: 11),
                  ),
                  onDeleted: () =>
                      onFilterChanged(filter.copyWith(clearWallet: true)),
                  visualDensity: VisualDensity.compact,
                ),
              if (filter.minAmount != null)
                InputChip(
                  label: Text(
                    'Min ${MoneyFormat.compact(filter.minAmount!, symbol: symbol)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onDeleted: () =>
                      onFilterChanged(filter.copyWith(clearMinAmount: true)),
                  visualDensity: VisualDensity.compact,
                ),
              if (filter.maxAmount != null)
                InputChip(
                  label: Text(
                    'Max ${MoneyFormat.compact(filter.maxAmount!, symbol: symbol)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onDeleted: () =>
                      onFilterChanged(filter.copyWith(clearMaxAmount: true)),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),

        if (totalCount == 0)
          const EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No transactions yet',
            message: 'Tap Add to record your first income or expense.',
          )
        else if (groups.isEmpty)
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppColors.radiusXl),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.search_off_rounded,
                      size: 28,
                      color: c.mutedForeground,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'No transactions match your current filters',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: c.mutedForeground),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: onClearAllFilters,
                      child: const Text('Reset filters'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6, left: 2, right: 2),
              child: Row(
                children: [
                  Text(
                    group.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: c.mutedForeground,
                    ),
                  ),
                  const Spacer(),
                  if (group.totalExpense > 0)
                    Text(
                      '-${MoneyFormat.money(group.totalExpense, symbol: symbol)}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: c.mutedForeground,
                      ),
                    ),
                  if (group.totalIncome > 0) ...[
                    if (group.totalExpense > 0) const SizedBox(width: 8),
                    Text(
                      '+${MoneyFormat.money(group.totalIncome, symbol: symbol)}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.income,
                      ),
                    ),
                  ],
                ],
              ),
            ),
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
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

/// One category budget: spent vs limit, percentage and a progress bar
/// (amber from 80%, red at 100%), plus edit and delete.
class _BudgetTile extends StatelessWidget {
  final Category category;
  final Budget budget;
  final double spent;
  final String symbol;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _BudgetTile({
    required this.category,
    required this.budget,
    required this.spent,
    required this.symbol,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pct = budget.amount > 0 ? spent / budget.amount : 0.0;
    final remaining = (budget.amount - spent).clamp(0.0, budget.amount);
    final overBudget = spent > budget.amount;
    final pctLabel = '${(pct * 100).round()}%';
    final color = pct >= 1
        ? AppColors.danger
        : pct >= 0.8
            ? AppColors.warning
            : c.primary;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
      ),
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(AppColors.radiusXl),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Color(category.color).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      category.iconData,
                      color: Color(category.color),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          category.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${MoneyFormat.money(spent, symbol: symbol)} of ${MoneyFormat.money(budget.amount, symbol: symbol)} · ${budget.frequency.label.toLowerCase()}',
                          style: TextStyle(
                            fontSize: 11,
                            color: c.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    pctLabel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: c.mutedForeground,
                    ),
                    onPressed: onEdit,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Edit limit',
                  ),
                  if (onDelete != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 16,
                        color: c.mutedForeground,
                      ),
                      onPressed: onDelete,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Delete budget',
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: pct.clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: c.border,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  overBudget
                      ? '${MoneyFormat.money(spent - budget.amount, symbol: symbol)} over budget'
                      : '${MoneyFormat.money(remaining, symbol: symbol)} remaining',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: overBudget ? AppColors.danger : Color(category.color),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A pill-shaped filter tab (All / Daily / Weekly / Monthly).
class _FrequencyTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FrequencyTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.primary.withValues(alpha: 0.14) : c.card,
          borderRadius: BorderRadius.circular(AppColors.radius2xl),
          border: Border.all(
            color: selected ? c.primary : c.border,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? c.primary : c.textSecondary,
          ),
        ),
      ),
    );
  }
}
