import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/category.dart';
import '../../models/transaction.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../add_transaction/add_transaction_screen.dart';
import '../format/money_format.dart';
import '../theme/app_theme.dart';
import '../widgets/category_avatar.dart';
import 'analytics_wave_chart.dart';
import 'analytics_widgets.dart';
import 'balance_trend_card.dart';
import 'income_vs_expense_card.dart';
import 'saving_plans_view.dart';
import 'spend_category_card.dart';

enum _TxHistorySpan {
  today('Today'),
  week('This week'),
  month('This month'),
  all('All');

  const _TxHistorySpan(this.label);
  final String label;
}

/// The Analytics tab (and `/analytics` route):
/// - Filter pills (`All`, `Income`, `Outcome`, `Savings`).
/// - Real-time counting figures (`CountingMoneyText`) that replay whenever
///   the Analytics tab is clicked or the user switches filter pills.
/// - Dual-wave spline graph with interactive spotlight & floating pill.
/// - Income & Outcome summary cards + monthly comparison insight banner.
/// - Expandable Spend by Category breakdown with per-category details.
/// - Upgraded Income vs Expense bar chart + Balance Trend chart.
/// - Transactions History + Saving Plans view under `Savings`.
class ReportsScreen extends StatefulWidget {
  /// Supplied by [HomeShell] so the real-time counting and graph animations
  /// replay each time the user taps onto the Analytics tab.
  final bool isActive;

  const ReportsScreen({super.key, this.isActive = true});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  AnalyticsFilter _filter = AnalyticsFilter.all;
  _TxHistorySpan _txSpan = _TxHistorySpan.month;

  /// Incremented whenever the page becomes active or the user changes tabs
  /// or taps Replay, causing numbers and graphs to animate from zero.
  int _motionKey = 1;

  @override
  void didUpdateWidget(covariant ReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      setState(() => _motionKey++);
    }
  }

  void _selectFilter(AnalyticsFilter f) {
    if (_filter == f) {
      setState(() => _motionKey++);
    } else {
      setState(() {
        _filter = f;
        _motionKey++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final p = AnalyticsPalette.of(context);
    final symbol = vm.settings.currencySymbol;
    final isDark = vm.settings.darkMode;
    final now = DateTime.now();

    // Total balance across wallets (falls back to net transaction sum).
    final totalBalance = vm.wallets.isNotEmpty
        ? vm.wallets.fold<double>(0, (sum, w) => sum + w.currentBalance)
        : vm.transactions.fold<double>(0, (sum, t) => sum + t.signedAmount);

    // Last 6 months cashflow (oldest first) for the wave and bar charts.
    final monthly = <MonthlyCashflow>[];
    for (var i = 5; i >= 0; i--) {
      final dt = DateTime(now.year, now.month - i, 1);
      final mStart = DateTime(dt.year, dt.month, 1);
      final mEnd = DateTime(dt.year, dt.month + 1, 0, 23, 59, 59, 999);
      monthly.add(
        MonthlyCashflow(
          month: dt,
          label: _shortMonth(dt.month),
          income: vm.incomeTotal(mStart, mEnd),
          expense: vm.spentTotal(mStart, mEnd),
        ),
      );
    }

    final totalIncome6m = monthly.fold<double>(0, (s, m) => s + m.income);
    final totalOutcome6m = monthly.fold<double>(0, (s, m) => s + m.expense);

    // Month-over-month expense comparison for the lavender insight banner.
    final thisMonthStart = DateTime(now.year, now.month, 1);
    final lastMonthStart = DateTime(now.year, now.month - 1, 1);
    final lastMonthEnd = DateTime(now.year, now.month, 0, 23, 59, 59, 999);
    final thisMonthExpense = vm.spentTotal(thisMonthStart, now);
    final lastMonthExpense = vm.spentTotal(lastMonthStart, lastMonthEnd);

    final double? expenseDeltaPct = lastMonthExpense > 0
        ? ((thisMonthExpense - lastMonthExpense) / lastMonthExpense) * 100
        : null;

    // Build category breakdown (expenses normally, or income when Income tab is active).
    final isIncomeMode = _filter == AnalyticsFilter.income;
    final categoryItems = _buildCategoryDetails(
      vm: vm,
      start: thisMonthStart,
      end: now,
      isIncome: isIncomeMode,
    );

    // Filter recent transactions for Transactions History.
    final historyTxs = _filterHistoryTransactions(vm.transactions, now);

    // Hero label and figure adapt to the active pill (`All`, `Income`, `Outcome`).
    final heroLabel = switch (_filter) {
      AnalyticsFilter.all => 'Total balance',
      AnalyticsFilter.income => 'Total income (6 months)',
      AnalyticsFilter.outcome => 'Total outcome (6 months)',
      AnalyticsFilter.savings => 'Total savings',
    };
    final heroAmount = switch (_filter) {
      AnalyticsFilter.all => totalBalance,
      AnalyticsFilter.income => totalIncome6m,
      AnalyticsFilter.outcome => totalOutcome6m,
      AnalyticsFilter.savings => 0.0,
    };

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: p.lime,
          backgroundColor: p.card,
          onRefresh: () async {
            await vm.refreshData();
            if (mounted) setState(() => _motionKey++);
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: AnalyticsTopBar(
                  title: _filter == AnalyticsFilter.savings
                      ? 'Saving Plans'
                      : 'Analytics',
                  showBack: Navigator.canPop(context),
                  isDarkMode: isDark,
                  onReplay: () => setState(() => _motionKey++),
                  onToggleTheme: () =>
                      vm.updateSettings(vm.settings..darkMode = !isDark),
                  onViewTransactions: () =>
                      Navigator.pushNamed(context, '/transactions'),
                ),
              ),

              // Filter pill strip: All / Income / Outcome / Savings
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      for (var i = 0; i < AnalyticsFilter.values.length; i++) ...[
                        Expanded(
                          child: _FilterPill(
                            label: AnalyticsFilter.values[i].label,
                            selected: _filter == AnalyticsFilter.values[i],
                            palette: p,
                            onTap: () =>
                                _selectFilter(AnalyticsFilter.values[i]),
                          ),
                        ),
                        if (i < AnalyticsFilter.values.length - 1)
                          const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                  child: _filter == AnalyticsFilter.savings
                      ? SavingPlansView(motionKey: _motionKey)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Hero total balance / income / outcome with live counting
                            Text(
                              heroLabel,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            CountingMoneyText(
                              target: heroAmount,
                              symbol: symbol,
                              motionKey: _motionKey,
                              signed: true,
                              style: TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 10),

                            // Dual-wave spline chart with motion & spotlight dot
                            AnalyticsWaveChart(
                              months: monthly,
                              filter: _filter,
                              symbol: symbol,
                              motionKey: _motionKey,
                            ),
                            const SizedBox(height: 16),

                            // Side-by-side Total Income & Total Outcome cards
                            Row(
                              children: [
                                Expanded(
                                  child: _MetricSummaryCard(
                                    title: 'Total Income',
                                    amount: totalIncome6m,
                                    symbol: symbol,
                                    motionKey: _motionKey,
                                    icon: Icons.account_balance_wallet_outlined,
                                    badgeColor: p.lime,
                                    badgeInk: p.limeInk,
                                    palette: p,
                                    selected: _filter == AnalyticsFilter.income,
                                    onTap: () => _selectFilter(
                                      _filter == AnalyticsFilter.income
                                          ? AnalyticsFilter.all
                                          : AnalyticsFilter.income,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _MetricSummaryCard(
                                    title: 'Total Outcome',
                                    amount: totalOutcome6m,
                                    symbol: symbol,
                                    motionKey: _motionKey,
                                    icon: Icons.credit_card_outlined,
                                    badgeColor: p.lavender,
                                    badgeInk: p.lavenderInk,
                                    palette: p,
                                    selected: _filter == AnalyticsFilter.outcome,
                                    onTap: () => _selectFilter(
                                      _filter == AnalyticsFilter.outcome
                                          ? AnalyticsFilter.all
                                          : AnalyticsFilter.outcome,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            // Soft lavender insight banner comparing this month vs last month
                            _ExpenseInsightBanner(
                              deltaPct: expenseDeltaPct,
                              thisMonthExpense: thisMonthExpense,
                              symbol: symbol,
                              motionKey: _motionKey,
                              palette: p,
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/transactions',
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Spend (or Income) by category with expandable per-category details
                            SpendCategoryCard(
                              title: isIncomeMode
                                  ? 'Income by category'
                                  : 'Spend by category',
                              subtitle:
                                  '${_fullMonth(now.month)} ${now.year} · ${categoryItems.length} ${categoryItems.length == 1 ? 'category' : 'categories'}',
                              items: categoryItems,
                              symbol: symbol,
                              motionKey: _motionKey,
                              emptyMessage: isIncomeMode
                                  ? 'No income recorded this month'
                                  : 'No spending recorded this month',
                            ),
                            const SizedBox(height: 16),

                            // Upgraded Income vs Expense chart with motion & tooltips
                            IncomeVsExpenseCard(
                              monthly: monthly,
                              symbol: symbol,
                              motionKey: _motionKey,
                            ),
                            const SizedBox(height: 16),

                            // Balance trend card
                            const BalanceTrendCard(),
                            const SizedBox(height: 20),

                            // Transactions History section
                            _TransactionsHistorySection(
                              transactions: historyTxs,
                              vm: vm,
                              symbol: symbol,
                              span: _txSpan,
                              palette: p,
                              onSpanChanged: (s) => setState(() => _txSpan = s),
                            ),
                            const SizedBox(height: 100),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<CategoryDetailData> _buildCategoryDetails({
    required TrackerViewModel vm,
    required DateTime start,
    required DateTime end,
    required bool isIncome,
  }) {
    final targetType = isIncome ? TxType.income : TxType.expense;
    final cats = isIncome ? vm.incomeCategories : vm.expenseCategories;
    final catMap = <String, Category>{for (final c in cats) c.id: c};

    final grouped = <String, List<TxRecord>>{};
    for (final tx in vm.transactions) {
      if (tx.type != targetType) continue;
      if (tx.dateTime.isBefore(start) || tx.dateTime.isAfter(end)) continue;
      final cid = tx.categoryId;
      if (!catMap.containsKey(cid)) continue;
      grouped.putIfAbsent(cid, () => []).add(tx);
    }

    final rawList = <CategoryDetailData>[];
    var total = 0.0;
    for (final entry in grouped.entries) {
      final txs = [...entry.value]
        ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
      final sum = txs.fold<double>(0, (s, t) => s + t.amount);
      if (sum <= 0) continue;
      total += sum;
      rawList.add(
        CategoryDetailData(
          category: catMap[entry.key]!,
          amount: sum,
          pct: 0,
          transactions: txs,
          budget: isIncome ? null : vm.budgetForCategory(entry.key),
        ),
      );
    }

    rawList.sort((a, b) => b.amount.compareTo(a.amount));
    return [
      for (final item in rawList)
        CategoryDetailData(
          category: item.category,
          amount: item.amount,
          pct: total > 0 ? item.amount / total : 0,
          transactions: item.transactions,
          budget: item.budget,
        ),
    ];
  }

  List<TxRecord> _filterHistoryTransactions(
    List<TxRecord> all,
    DateTime now,
  ) {
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(const Duration(days: 6));
    final monthStart = DateTime(now.year, now.month, 1);

    return all.where((tx) {
      if (_filter == AnalyticsFilter.income && tx.type != TxType.income) {
        return false;
      }
      if (_filter == AnalyticsFilter.outcome && tx.type != TxType.expense) {
        return false;
      }
      switch (_txSpan) {
        case _TxHistorySpan.today:
          return !tx.dateTime.isBefore(todayStart);
        case _TxHistorySpan.week:
          return !tx.dateTime.isBefore(weekStart);
        case _TxHistorySpan.month:
          return !tx.dateTime.isBefore(monthStart);
        case _TxHistorySpan.all:
          return true;
      }
    }).take(10).toList();
  }

  String _shortMonth(int m) => const [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ][m - 1];

  String _fullMonth(int m) => const [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ][m - 1];
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final AnalyticsPalette palette;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? palette.lime : palette.cardElevated,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? palette.lime : palette.border,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? palette.limeInk : palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricSummaryCard extends StatelessWidget {
  final String title;
  final double amount;
  final String symbol;
  final int motionKey;
  final IconData icon;
  final Color badgeColor;
  final Color badgeInk;
  final AnalyticsPalette palette;
  final bool selected;
  final VoidCallback onTap;

  const _MetricSummaryCard({
    required this.title,
    required this.amount,
    required this.symbol,
    required this.motionKey,
    required this.icon,
    required this.badgeColor,
    required this.badgeInk,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected ? badgeColor : palette.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: badgeInk, size: 20),
              ),
              const SizedBox(height: 14),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: CountingMoneyText(
                  target: amount,
                  symbol: symbol,
                  motionKey: motionKey,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpenseInsightBanner extends StatelessWidget {
  final double? deltaPct;
  final double thisMonthExpense;
  final String symbol;
  final int motionKey;
  final AnalyticsPalette palette;
  final VoidCallback onTap;

  const _ExpenseInsightBanner({
    required this.deltaPct,
    required this.thisMonthExpense,
    required this.symbol,
    required this.motionKey,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final delta = deltaPct;
    final isUp = (delta ?? 0) > 0;
    final isDown = (delta ?? 0) < 0;

    final subtitle = delta == null
        ? 'Spent ${MoneyFormat.money(thisMonthExpense, symbol: symbol)} so far this month'
        : isUp
            ? 'Expense was up than last month'
            : isDown
                ? 'Expense was down from last month'
                : 'Expense matches last month';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [palette.lavender, palette.lavenderDeep],
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (delta != null)
                      CountingPercentText(
                        target: delta.abs(),
                        motionKey: motionKey,
                        decimals: 1,
                        prefix: isUp
                            ? '+'
                            : isDown
                                ? '-'
                                : '',
                        suffix: isUp
                            ? '% ↑'
                            : isDown
                                ? '% ↓'
                                : '%',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: palette.lavenderInk,
                        ),
                      )
                    else
                      Text(
                        'Monthly overview',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: palette.lavenderInk,
                        ),
                      ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: palette.lavenderInk.withValues(alpha: 0.78),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: palette.lavenderInk,
                size: 24,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TransactionsHistorySection extends StatelessWidget {
  final List<TxRecord> transactions;
  final TrackerViewModel vm;
  final String symbol;
  final _TxHistorySpan span;
  final AnalyticsPalette palette;
  final ValueChanged<_TxHistorySpan> onSpanChanged;

  const _TransactionsHistorySection({
    required this.transactions,
    required this.vm,
    required this.symbol,
    required this.span,
    required this.palette,
    required this.onSpanChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Transactions History',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
            PopupMenuButton<_TxHistorySpan>(
              color: p.cardElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: p.border),
              ),
              onSelected: onSpanChanged,
              itemBuilder: (_) => [
                for (final s in _TxHistorySpan.values)
                  PopupMenuItem(
                    value: s,
                    child: Text(
                      s.label,
                      style: TextStyle(
                        color: s == span ? p.lime : p.textPrimary,
                        fontWeight:
                            s == span ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      span.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Transform.rotate(
                      angle: math.pi / 2,
                      child: Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (transactions.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.border),
            ),
            child: Text(
              'No transactions in ${span.label.toLowerCase()}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < transactions.length; i++) ...[
                  _HistoryTxRow(
                    tx: transactions[i],
                    vm: vm,
                    symbol: symbol,
                    palette: p,
                  ),
                  if (i < transactions.length - 1)
                    Divider(
                      height: 1,
                      indent: 64,
                      endIndent: 16,
                      color: p.border.withValues(alpha: 0.7),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _HistoryTxRow extends StatelessWidget {
  final TxRecord tx;
  final TrackerViewModel vm;
  final String symbol;
  final AnalyticsPalette palette;

  const _HistoryTxRow({
    required this.tx,
    required this.vm,
    required this.symbol,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final cat = vm.categoryById(tx.categoryId);
    final wallet = vm.walletById(tx.walletId);
    final isTransfer = tx.type == TxType.transfer;
    final isIncome = tx.type == TxType.income || (tx.isOneSided && tx.isOneSidedIn);

    final title = tx.isOneSided
        ? (tx.note.isNotEmpty ? tx.note : (tx.isOneSidedIn ? 'Money in' : 'Money out'))
        : isTransfer
            ? '${wallet.name} → ${vm.walletById(tx.toWalletId ?? tx.walletId).name}'
            : (tx.note.isNotEmpty
                ? tx.note
                : (cat?.name ?? (tx.type == TxType.income ? 'Income' : 'Expense')));

    final avatarColor = cat != null
        ? Color(cat.color)
        : (isIncome ? p.lime : p.lavender);

    final sign = isTransfer
        ? ''
        : (isIncome ? '+' : '-');
    final amountColor = isTransfer
        ? p.textSecondary
        : (isIncome
            ? (p.isDark ? p.lime : AppColors.success)
            : p.textPrimary);

    return InkWell(
      onTap: tx.isOneSided
          ? null
          : () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AddTransactionScreen(edit: tx)),
              ),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CategoryAvatar(
              icon: isTransfer ? '' : (cat?.icon ?? ''),
              color: avatarColor,
              size: 40,
              fallback: isTransfer ? Icons.swap_horiz : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${wallet.name} · ${MoneyFormat.shortDay(tx.dateTime)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$sign${MoneyFormat.money(tx.amount, symbol: symbol)}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: amountColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
