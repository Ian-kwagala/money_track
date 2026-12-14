import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/debt.dart';
import '../../models/transaction.dart';
import '../../models/wallet.dart';
import '../../services/cloud/sync_service.dart';
import '../../services/transaction_organizer.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../account/cloud_account_screen.dart';
import '../add_transaction/add_transaction_screen.dart';
import '../add_transaction/quick_add_sheet.dart';
import '../format/money_format.dart';
import '../theme/app_theme.dart';
import '../widgets/alerts_bell.dart';
import '../widgets/announcement_banner.dart';
import '../widgets/capture_review_banner.dart';
import '../widgets/empty_state.dart';
import '../widgets/skeleton/skeleton_loading.dart';
import '../widgets/transaction_filter_sheet.dart';
import '../widgets/transaction_tile.dart';
import '../widgets/wallet_editor.dart';

/// The Home tab: curved emerald hero summary at the top followed by the
/// searchable, groupable Transaction History (latest 5 transactions by default).
///
/// Layout structure:
/// - Top curved hero card (app primary colours): greeting + avatar, alerts &
///   theme toggle, Total Balance across regular income/spending wallets, three
///   quick action buttons (`Add`, `Wallets`, `More`), and `Money In` /
///   `Money Out` cards showing today's totals with this month's totals right
///   underneath.
/// - `Wallets` opens a live status sheet for every wallet the user added.
/// - `More` opens a wallet-groups status sheet (Income wallets, Savings,
///   Debts) plus quick navigation to Bills, Daily spend, Categories, etc.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  TransactionGroupBy _groupBy = TransactionGroupBy.day;
  TransactionFilter _filter = const TransactionFilter();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Opens the filter bottom sheet so the user can filter recent transactions
  /// by type, category, wallet, or amount range.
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

  /// Reads [SyncService] if mounted in the widget tree, returning null in
  /// isolated tests that only provide [TrackerViewModel].
  SyncService? _maybeSync(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<SyncService>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  String _greeting(DateTime now) {
    final h = now.hour;
    if (h < 12) return 'Good morning!';
    if (h < 17) return 'Good afternoon!';
    return 'Good evening!';
  }

  Future<void> _openQuickAdd() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const QuickAddSheet(),
    );
  }

  /// Shows every wallet the user has added, its type, and its current balance,
  /// with one-tap add/edit support.
  Future<void> _showWalletsSheet(TrackerViewModel vm) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _WalletsStatusSheet(parentContext: context),
    );
  }

  /// Shows the status of the different wallet groups (Income wallets, Savings,
  /// Debts) along with shortcuts to secondary screens.
  Future<void> _showMoreGroupsSheet(TrackerViewModel vm) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MoreWalletGroupsSheet(
        onOpenWallets: () {
          Navigator.pop(ctx);
          _showWalletsSheet(vm);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final sync = _maybeSync(context);
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (vm.isLoading) {
      return Scaffold(
        backgroundColor: c.bg,
        body: const SafeArea(
          top: false,
          child: DashboardSkeleton(),
        ),
      );
    }

    final symbol = vm.settings.currencySymbol;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final monthStart = DateTime(now.year, now.month, 1);

    // Today and Month totals for the Money In / Money Out hero cards.
    final incomeToday = vm.incomeTotal(todayStart, now);
    final spentToday = vm.spentTotal(todayStart, now);
    final incomeThisMonth = vm.incomeTotal(monthStart, now);
    final spentThisMonth = vm.spentTotal(monthStart, now);

    // Regular income/spending wallets exclude Savings wallets as requested.
    final incomeWallets =
        vm.wallets.where((w) => w.type != WalletType.savings).toList();
    final incomeWalletsTotal = incomeWallets.fold<double>(
      0,
      (sum, w) => sum + w.currentBalance,
    );
    final netFromTransactions = vm.transactions.fold<double>(
      0,
      (sum, tx) => sum + tx.signedAmount,
    );
    final displayBalance =
        vm.wallets.isNotEmpty ? incomeWalletsTotal : netFromTransactions;

    // Filter and group recent transactions (latest 5 by default, up to 15 when
    // actively searching/filtering).
    final filteredTransactions = TransactionOrganizer.applyFilter(
      transactions: vm.transactions,
      filter: _filter,
      categoryById: vm.categoryById,
      walletById: vm.walletById,
    );
    final recentSlice = filteredTransactions
        .take(_filter.hasAnyFilter ? 15 : 5)
        .toList();
    final recentGroups = TransactionOrganizer.groupTransactions(
      transactions: recentSlice,
      groupBy: _groupBy,
      now: now,
    );

    final heroGradient = isDark
        ? const [Color(0xFF0D251C), Color(0xFF14382C)]
        : const [AppColors.primaryDark, AppColors.primary];

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          color: c.primary,
          onRefresh: () async {
            final syncRef = _maybeSync(context, listen: false);
            await vm.refreshData();
            if (syncRef != null && syncRef.isEnabled) {
              await syncRef.syncNow();
            }
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Curved top hero section matching the reference layout using the
              // app's own emerald theme palette.
              SliverToBoxAdapter(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: heroGradient,
                    ),
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(34),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primaryDark.withValues(
                          alpha: isDark ? 0.35 : 0.18,
                        ),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                      child: Column(
                        children: [
                          // Greeting row with avatar, alerts bell, and dark-mode toggle
                          Row(
                            children: [
                              _UserGreetingChip(
                                name: vm.currentUser.name,
                                greeting: _greeting(now),
                                onTap: () =>
                                    Navigator.pushNamed(context, '/account'),
                              ),
                              const Spacer(),
                              AlertsBell(
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.14),
                                borderColor:
                                    Colors.white.withValues(alpha: 0.16),
                                iconColor: Colors.white,
                                badgeBorderColor: heroGradient.last,
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                key: const Key('theme_toggle_button'),
                                onTap: () => vm.updateSettings(
                                  vm.settings..darkMode = !vm.settings.darkMode,
                                ),
                                borderRadius: BorderRadius.circular(28),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.16),
                                    ),
                                  ),
                                  child: Icon(
                                    vm.settings.darkMode
                                        ? Icons.wb_sunny_outlined
                                        : Icons.dark_mode_outlined,
                                    color: Colors.white,
                                    size: 19,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),

                          // Big Total Balance (all income/spending wallets)
                          Text(
                            incomeWallets.isNotEmpty
                                ? 'Total Balance · ${incomeWallets.length} income ${incomeWallets.length == 1 ? 'wallet' : 'wallets'}'
                                : 'Total Balance',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.78),
                            ),
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _SplitMoneyText(
                              amount: displayBalance,
                              symbol: symbol,
                              signed: true,
                              wholeStyle: const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.7,
                                color: Colors.white,
                              ),
                              decimalStyle: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: Colors.white.withValues(alpha: 0.62),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),

                          // 3 circular action buttons: Add | Wallets | More
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _HeroCircleAction(
                                key: const Key('hero_add_button'),
                                icon: Icons.add_rounded,
                                label: 'Add',
                                highlighted: false,
                                onTap: _openQuickAdd,
                              ),
                              const SizedBox(width: 28),
                              _HeroCircleAction(
                                key: const Key('hero_wallets_button'),
                                icon: Icons.account_balance_wallet_outlined,
                                label: 'Wallets',
                                highlighted: true,
                                onTap: () => _showWalletsSheet(vm),
                              ),
                              const SizedBox(width: 28),
                              _HeroCircleAction(
                                key: const Key('hero_more_button'),
                                icon: Icons.more_vert,
                                label: 'More',
                                highlighted: false,
                                onTap: () => _showMoreGroupsSheet(vm),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),

                          // Side-by-side Money In & Money Out cards (Today + This month)
                          Row(
                            children: [
                              Expanded(
                                child: _HeroFlowCard(
                                  label: 'Money In',
                                  todayAmount: incomeToday,
                                  monthAmount: incomeThisMonth,
                                  symbol: symbol,
                                  isIncome: true,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _HeroFlowCard(
                                  label: 'Money Out',
                                  todayAmount: spentToday,
                                  monthAmount: spentThisMonth,
                                  symbol: symbol,
                                  isIncome: false,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: AnnouncementBanner()),
              const SliverToBoxAdapter(child: CaptureReviewBanner()),

              // Transaction History section below the curved hero card
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sync != null && sync.isEnabled) ...[
                        _CloudSyncPill(sync: sync),
                        const SizedBox(height: 12),
                      ],
                      _RecentSection(
                        groups: recentGroups,
                        hasTransactions: vm.transactions.isNotEmpty,
                        groupBy: _groupBy,
                        onGroupByChanged: (g) => setState(() => _groupBy = g),
                        filter: _filter,
                        onFilterChanged: (f) => setState(() => _filter = f),
                        onOpenFilters: () => _openFilterSheet(vm),
                        searchController: _searchCtrl,
                        onSearchChanged: (value) => setState(
                          () => _filter = _filter.copyWith(query: value),
                        ),
                        onClearSearch: () {
                          _searchCtrl.clear();
                          setState(
                            () => _filter = _filter.copyWith(query: ''),
                          );
                        },
                        onClearAllFilters: () {
                          _searchCtrl.clear();
                          setState(() => _filter = const TransactionFilter());
                        },
                        symbol: symbol,
                        vm: vm,
                        onAddTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AddTransactionScreen(),
                          ),
                        ),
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
}

class _UserGreetingChip extends StatelessWidget {
  final String name;
  final String greeting;
  final VoidCallback onTap;

  const _UserGreetingChip({
    required this.name,
    required this.greeting,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty ? trimmed[0].toUpperCase() : '';
    final firstName = trimmed.isNotEmpty ? trimmed.split(' ').first : '';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
            ),
            alignment: Alignment.center,
            child: initial.isNotEmpty
                ? Text(
                    initial,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : const Icon(
                    Icons.person_outline,
                    color: Colors.white,
                    size: 19,
                  ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                greeting,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (firstName.isNotEmpty)
                Text(
                  firstName,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SplitMoneyText extends StatelessWidget {
  final double amount;
  final String symbol;
  final bool signed;
  final TextStyle wholeStyle;
  final TextStyle decimalStyle;

  const _SplitMoneyText({
    required this.amount,
    required this.symbol,
    this.signed = false,
    required this.wholeStyle,
    required this.decimalStyle,
  });

  @override
  Widget build(BuildContext context) {
    final sign = signed && amount < 0 ? '-' : '';
    final fixed = amount.abs().toStringAsFixed(2);
    final dotIdx = fixed.indexOf('.');
    final wholeNum = int.tryParse(fixed.substring(0, dotIdx)) ?? 0;
    final decimals = fixed.substring(dotIdx);
    final formattedWhole = NumberFormat('#,##0').format(wholeNum);

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$sign$symbol $formattedWhole', style: wholeStyle),
          TextSpan(text: decimals, style: decimalStyle),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _HeroCircleAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;
  final VoidCallback onTap;

  const _HeroCircleAction({
    super.key,
    required this.icon,
    required this.label,
    required this.highlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: highlighted ? 52 : 48,
              height: highlighted ? 52 : 48,
              decoration: BoxDecoration(
                color: highlighted
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.14),
                shape: BoxShape.circle,
                border: highlighted
                    ? null
                    : Border.all(color: Colors.white.withValues(alpha: 0.18)),
                boxShadow: highlighted
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.16),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                icon,
                color: highlighted ? AppColors.primary : Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: highlighted ? FontWeight.w700 : FontWeight.w600,
                color: Colors.white.withValues(alpha: highlighted ? 1.0 : 0.9),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Today's Money In / Money Out card inside the curved hero, with this month's
/// total shown right below the big daily figure.
class _HeroFlowCard extends StatelessWidget {
  final String label;
  final double todayAmount;
  final double monthAmount;
  final String symbol;
  final bool isIncome;

  const _HeroFlowCard({
    required this.label,
    required this.todayAmount,
    required this.monthAmount,
    required this.symbol,
    required this.isIncome,
  });

  @override
  Widget build(BuildContext context) {
    final badgeColor = isIncome
        ? const Color(0xFF4ADE80)
        : const Color(0xFFFCA5A5);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isIncome ? Icons.call_received : Icons.call_made,
                  color: badgeColor,
                  size: 15,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: _formatPlainAmount(todayAmount),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  TextSpan(
                    text: ' ${symbol.toLowerCase()}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${_formatPlainAmount(monthAmount)} ${symbol.toLowerCase()} (month)',
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.78),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatPlainAmount(double amount) {
    final abs = amount.abs();
    return abs == abs.roundToDouble()
        ? NumberFormat('#,##0').format(abs)
        : NumberFormat('#,##0.##').format(abs);
  }
}

/// Bottom sheet opened by the `Wallets` action button: shows every wallet the
/// user added and its current balance, with add/edit actions.
class _WalletsStatusSheet extends StatelessWidget {
  final BuildContext parentContext;

  const _WalletsStatusSheet({required this.parentContext});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final c = context.colors;
    final symbol = vm.settings.currencySymbol;
    final wallets = vm.wallets;
    final incomeWallets =
        wallets.where((w) => w.type != WalletType.savings).toList();
    final savingsWallets =
        wallets.where((w) => w.type == WalletType.savings).toList();
    final incomeTotal =
        incomeWallets.fold<double>(0, (s, w) => s + w.currentBalance);
    final savingsTotal =
        savingsWallets.fold<double>(0, (s, w) => s + w.currentBalance);

    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        MediaQuery.viewPaddingOf(context).bottom + 20,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Your Wallets',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${wallets.length} wallet${wallets.length == 1 ? '' : 's'} · Income total ${MoneyFormat.signed(incomeTotal, symbol: symbol)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      showWalletEditor(parentContext);
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add'),
                  ),
                ],
              ),
              if (savingsWallets.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: c.elevated,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.savings_outlined,
                        size: 16,
                        color: c.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Savings wallets (${savingsWallets.length})',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        MoneyFormat.signed(savingsTotal, symbol: symbol),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: c.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (wallets.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'No wallets added yet. Tap Add to create one.',
                      style: TextStyle(fontSize: 13, color: c.mutedForeground),
                    ),
                  ),
                )
              else
                for (final w in wallets) ...[
                  _WalletStatusRow(
                    wallet: w,
                    txCount: vm.transactionCountForWallet(w.id),
                    symbol: symbol,
                    onTap: () {
                      Navigator.pop(context);
                      showWalletEditor(parentContext, wallet: w);
                    },
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletStatusRow extends StatelessWidget {
  final Wallet wallet;
  final int txCount;
  final String symbol;
  final VoidCallback onTap;

  const _WalletStatusRow({
    required this.wallet,
    required this.txCount,
    required this.symbol,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = wallet.color != 0 ? Color(wallet.color) : c.primary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(wallet.type.icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    wallet.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${wallet.type.label} · $txCount ${txCount == 1 ? 'transaction' : 'transactions'}',
                    style: TextStyle(fontSize: 11.5, color: c.mutedForeground),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  MoneyFormat.signed(wallet.currentBalance, symbol: symbol),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: wallet.currentBalance < 0
                        ? AppColors.danger
                        : c.textPrimary,
                  ),
                ),
                Text(
                  'Tap to edit',
                  style: TextStyle(fontSize: 10, color: c.mutedForeground),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet opened by the `More` action button: shows the status of the
/// wallet groups (Income, Savings, Debts) and quick navigation to tools.
class _MoreWalletGroupsSheet extends StatelessWidget {
  final VoidCallback onOpenWallets;

  const _MoreWalletGroupsSheet({required this.onOpenWallets});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final c = context.colors;
    final symbol = vm.settings.currencySymbol;

    final incomeWallets =
        vm.wallets.where((w) => w.type != WalletType.savings).toList();
    final incomeTotal =
        incomeWallets.fold<double>(0, (s, w) => s + w.currentBalance);

    final savingsWallets =
        vm.wallets.where((w) => w.type == WalletType.savings).toList();
    final savingsWalletTotal =
        savingsWallets.fold<double>(0, (s, w) => s + w.currentBalance);
    final goalsSaved =
        vm.savingsGoals.fold<double>(0, (s, g) => s + g.currentAmount);
    final goalsTarget =
        vm.savingsGoals.fold<double>(0, (s, g) => s + g.targetAmount);
    final totalSavings = savingsWalletTotal + goalsSaved;

    final openDebts = vm.debts.where((d) => !d.isSettled).toList();
    final owedToMe = openDebts
        .where((d) => d.direction == DebtDirection.owedToMe)
        .fold<double>(0, (s, d) => s + d.amount);
    final owedByMe = openDebts
        .where((d) => d.direction == DebtDirection.owedByMe)
        .fold<double>(0, (s, d) => s + d.amount);
    final netDebt = owedToMe - owedByMe;

    final dueBillsCount = vm.bills.where((b) => b.isDueWithin(7)).length;

    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        MediaQuery.viewPaddingOf(context).bottom + 20,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Wallet Groups Status',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Overview across your income, savings, and debt groups',
                style: TextStyle(fontSize: 12, color: c.mutedForeground),
              ),
              const SizedBox(height: 14),

              // 1. Income wallets group
              _GroupStatusCard(
                icon: Icons.account_balance_wallet_outlined,
                color: c.primary,
                title: 'Income Wallets',
                subtitle:
                    '${incomeWallets.length} active ${incomeWallets.length == 1 ? 'wallet' : 'wallets'} (Cash, Mobile Money, Bank, Card)',
                amount: MoneyFormat.signed(incomeTotal, symbol: symbol),
                onTap: onOpenWallets,
              ),
              const SizedBox(height: 10),

              // 2. Savings group (Savings wallets + Savings goals)
              _GroupStatusCard(
                icon: Icons.savings_outlined,
                color: AppColors.success,
                title: 'Savings Group',
                subtitle: vm.savingsGoals.isEmpty && savingsWallets.isEmpty
                    ? 'No saving plans or savings wallets yet'
                    : '${vm.savingsGoals.length} saving ${vm.savingsGoals.length == 1 ? 'plan' : 'plans'} · Target ${MoneyFormat.compact(goalsTarget, symbol: symbol)}',
                amount: MoneyFormat.money(totalSavings, symbol: symbol),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.pushNamed(context, '/goals');
                },
              ),
              const SizedBox(height: 10),

              // 3. Debts group
              _GroupStatusCard(
                icon: Icons.handshake_outlined,
                color: netDebt >= 0 ? AppColors.info : AppColors.danger,
                title: 'Debts Group',
                subtitle: openDebts.isEmpty
                    ? 'No open debts'
                    : 'Owed to you ${MoneyFormat.compact(owedToMe, symbol: symbol)} · You owe ${MoneyFormat.compact(owedByMe, symbol: symbol)}',
                amount: MoneyFormat.signed(netDebt, symbol: symbol),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.pushNamed(context, '/debts');
                },
              ),
              const SizedBox(height: 18),

              Text(
                'Quick Navigation',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.mutedForeground,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _QuickLinkChip(
                    icon: Icons.receipt_long_outlined,
                    label: dueBillsCount > 0
                        ? 'Bills ($dueBillsCount due)'
                        : 'Bills',
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/recurring');
                    },
                  ),
                  _QuickLinkChip(
                    icon: Icons.today_outlined,
                    label: 'Daily spend',
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/daily');
                    },
                  ),
                  _QuickLinkChip(
                    icon: Icons.receipt_outlined,
                    label: 'All transactions',
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/transactions');
                    },
                  ),
                  _QuickLinkChip(
                    icon: Icons.category_outlined,
                    label: 'Categories',
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/categories');
                    },
                  ),
                  _QuickLinkChip(
                    icon: Icons.sms_outlined,
                    label: 'Auto-capture',
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.pushNamed(context, '/capture');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupStatusCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String amount;
  final VoidCallback onTap;

  const _GroupStatusCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: c.mutedForeground),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  amount,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: c.mutedForeground,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickLinkChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickLinkChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: c.primary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact Firestore sync status pill shown when cloud sync is enabled.
class _CloudSyncPill extends StatelessWidget {
  final SyncService sync;

  const _CloudSyncPill({required this.sync});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (label, icon, color) = switch (sync.status) {
      SyncStatus.synced => (
          'Cloud sync · Up to date',
          Icons.cloud_done_outlined,
          c.primary
        ),
      SyncStatus.syncing => (
          'Cloud sync · Syncing...',
          Icons.cloud_sync_outlined,
          AppColors.info
        ),
      SyncStatus.offline => (
          'Cloud sync · Offline (${sync.pendingCount} queued)',
          Icons.cloud_off_outlined,
          AppColors.warning
        ),
      SyncStatus.error => (
          'Cloud sync · Needs attention',
          Icons.cloud_off_outlined,
          AppColors.danger
        ),
      SyncStatus.needsAccountChoice => (
          'Cloud sync · Account switch pending',
          Icons.manage_accounts_outlined,
          AppColors.warning
        ),
      SyncStatus.signedOut => (
          'Cloud sync · Sign in to back up to Firestore',
          Icons.cloud_upload_outlined,
          c.mutedForeground
        ),
      SyncStatus.disabled => (
          'Local storage only',
          Icons.storage_outlined,
          c.mutedForeground
        ),
    };

    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CloudAccountScreen()),
      ),
      borderRadius: BorderRadius.circular(AppColors.radius2xl),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(AppColors.radius2xl),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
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

/// Transaction History section grouped by Day, Week, or Month, with inline
/// search and value filters (type, category, wallet, amount range).
class _RecentSection extends StatelessWidget {
  final List<TransactionGroup> groups;
  final bool hasTransactions;
  final TransactionGroupBy groupBy;
  final ValueChanged<TransactionGroupBy> onGroupByChanged;
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onFilterChanged;
  final VoidCallback onOpenFilters;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onClearAllFilters;
  final String symbol;
  final TrackerViewModel vm;
  final VoidCallback onAddTap;

  const _RecentSection({
    required this.groups,
    required this.hasTransactions,
    required this.groupBy,
    required this.onGroupByChanged,
    required this.filter,
    required this.onFilterChanged,
    required this.onOpenFilters,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onClearAllFilters,
    required this.symbol,
    required this.vm,
    required this.onAddTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isSearching = filter.query.trim().isNotEmpty;
    final activeFilterCount = filter.activeValueFilterCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Transaction History',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              key: const Key('dashboard_add_transaction_button'),
              onPressed: onAddTap,
              icon: const Icon(Icons.add_circle_outline, size: 15),
              label: const Text('Add'),
              style: TextButton.styleFrom(
                foregroundColor: c.primary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: () => Navigator.pushNamed(context, '/transactions'),
              child: Text(
                'See all',
                style: TextStyle(
                  color: c.primary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (hasTransactions) ...[
          // Search bar + Filter button row
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('dashboard_search_bar'),
                  controller: searchController,
                  onChanged: onSearchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search by title, category, or note...',
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: c.mutedForeground,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 18,
                      color: c.mutedForeground,
                    ),
                    suffixIcon: isSearching
                        ? IconButton(
                            key: const Key('dashboard_search_clear'),
                            icon: Icon(
                              Icons.close,
                              size: 18,
                              color: c.mutedForeground,
                            ),
                            tooltip: 'Clear search',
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
                key: const Key('dashboard_filter_button'),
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

          // Day / Week / Month grouping pills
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
                  key: Key('dashboard_group_${option.name}'),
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
          const SizedBox(height: 10),
        ],
        if (!hasTransactions)
          const EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No transactions yet',
            message: 'Tap + to add your first expense.',
          )
        else if (groups.isEmpty && filter.hasAnyFilter)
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
                      isSearching
                          ? 'No transactions matching "${filter.query}"'
                          : 'No transactions match your current filters',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: c.mutedForeground),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: onClearAllFilters,
                      child: const Text('Clear filters'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
          ),
      ],
    );
  }
}
