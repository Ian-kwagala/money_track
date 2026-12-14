import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/budget.dart';
import '../../models/category.dart';
import '../../models/transaction.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../add_transaction/add_transaction_screen.dart';
import '../format/money_format.dart';
import '../theme/app_theme.dart';
import '../widgets/category_avatar.dart';
import 'analytics_widgets.dart';

/// Time period choices for the Spend by Category breakdown and Category Details.
enum CategoryPeriod {
  today('Today'),
  week('This week'),
  month('This month'),
  year('This year'),
  all('All time'),
  custom('Custom range');

  const CategoryPeriod(this.label);
  final String label;

  /// Inclusive start DateTime for filtering transactions up to [now].
  /// Returns null for [all] or [custom] (which uses an explicit [DateTimeRange]).
  DateTime? startFor(DateTime now, {DateTimeRange? customRange}) {
    switch (this) {
      case CategoryPeriod.today:
        return DateTime(now.year, now.month, now.day);
      case CategoryPeriod.week:
        return DateTime(now.year, now.month, now.day)
            .subtract(const Duration(days: 6));
      case CategoryPeriod.month:
        return DateTime(now.year, now.month, 1);
      case CategoryPeriod.year:
        return DateTime(now.year, 1, 1);
      case CategoryPeriod.all:
        return null;
      case CategoryPeriod.custom:
        if (customRange == null) return null;
        final s = customRange.start;
        return DateTime(s.year, s.month, s.day);
    }
  }

  /// Inclusive end DateTime for filtering transactions.
  DateTime endFor(DateTime now, {DateTimeRange? customRange}) {
    if (this == CategoryPeriod.custom && customRange != null) {
      final e = customRange.end;
      return DateTime(e.year, e.month, e.day, 23, 59, 59, 999);
    }
    return now;
  }

  /// Human-readable label, showing chosen dates when [customRange] is active.
  String displayLabel({DateTimeRange? customRange}) {
    if (this == CategoryPeriod.custom && customRange != null) {
      return '${MoneyFormat.shortDay(customRange.start)} – ${MoneyFormat.shortDay(customRange.end)}';
    }
    return label;
  }
}

/// Opens a clean date-range picker for Spend by Category / Category Details.
Future<DateTimeRange?> pickCategoryDateRange(
  BuildContext context,
  DateTimeRange? initial,
) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final fallback = DateTimeRange(
    start: DateTime(now.year, now.month, 1),
    end: today,
  );
  return showDateRangePicker(
    context: context,
    firstDate: DateTime(2020, 1, 1),
    lastDate: today,
    initialDateRange: initial ?? fallback,
  );
}

/// Aggregated statistics and matching transactions for a single category
/// during the active period.
class CategoryDetailData {
  final Category category;
  final double amount;
  final double pct;
  final List<TxRecord> transactions;
  final Budget? budget;

  const CategoryDetailData({
    required this.category,
    required this.amount,
    required this.pct,
    required this.transactions,
    this.budget,
  });

  int get count => transactions.length;
  double get average => count > 0 ? amount / count : 0;
  double get largest => transactions.fold<double>(
        0,
        (maxVal, t) => t.amount > maxVal ? t.amount : maxVal,
      );
  double get smallest => transactions.isEmpty
      ? 0
      : transactions.fold<double>(
          transactions.first.amount,
          (minVal, t) => t.amount < minVal ? t.amount : minVal,
        );
}

/// Interactive category breakdown card with:
/// - Period selector (`Today`, `This week`, `This month`, `This year`, `All time`).
/// - Animated multi-segment donut ring that sweeps in on load / period change.
/// - Real-time counting total (or selected category total) in the donut center.
/// - Tappable category rows that expand inline AND provide a dedicated
///   `Summary & history` sheet with full category stats, wallet split, and
///   complete category transaction history.
class SpendCategoryCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<CategoryDetailData> items;
  final String symbol;
  final int motionKey;
  final String emptyMessage;
  final CategoryPeriod period;
  final DateTimeRange? customRange;
  final ValueChanged<CategoryPeriod> onPeriodChanged;
  final bool isIncomeMode;

  const SpendCategoryCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.items,
    required this.symbol,
    required this.motionKey,
    required this.period,
    this.customRange,
    required this.onPeriodChanged,
    this.isIncomeMode = false,
    this.emptyMessage = 'No spending recorded in this period',
  });

  @override
  State<SpendCategoryCard> createState() => _SpendCategoryCardState();
}

class _SpendCategoryCardState extends State<SpendCategoryCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ringController;
  late final Animation<double> _ringSweep;

  /// Currently expanded/selected category ID, or null when collapsed.
  String? _selectedCategoryId;

  /// Tracks categories whose inline transaction list (beyond 5 rows) is expanded.
  final Set<String> _showAllTx = <String>{};

  @override
  void initState() {
    super.initState();
    _ringController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _ringSweep = CurvedAnimation(
      parent: _ringController,
      curve: Curves.easeOutCubic,
    );
    _ringController.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant SpendCategoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motionKey != oldWidget.motionKey ||
        widget.period != oldWidget.period) {
      _ringController.forward(from: 0);
    }
    if (_selectedCategoryId != null &&
        !widget.items.any((e) => e.category.id == _selectedCategoryId)) {
      _selectedCategoryId = null;
    }
  }

  @override
  void dispose() {
    _ringController.dispose();
    super.dispose();
  }

  void _toggleCategory(String id) {
    setState(() {
      _selectedCategoryId = _selectedCategoryId == id ? null : id;
    });
  }

  Future<void> _openCategoryDetailsSheet(CategoryDetailData data) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CategoryDetailsSheet(
        category: data.category,
        initialPeriod: widget.period,
        initialCustomRange: widget.customRange,
        isIncomeMode: widget.isIncomeMode,
        symbol: widget.symbol,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AnalyticsPalette.of(context);
    final total = widget.items.fold<double>(0, (sum, e) => sum + e.amount);
    final selected = _selectedCategoryId == null
        ? null
        : widget.items
            .where((e) => e.category.id == _selectedCategoryId)
            .firstOrNull;

    final centerAmount = selected?.amount ?? total;
    final centerLabel = selected != null
        ? '${selected.category.name} (${(selected.pct * 100).round()}%)'
        : 'Total';

    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: TextStyle(fontSize: 11, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Period selector pill so the user can choose which expenses to view
              PopupMenuButton<CategoryPeriod>(
                color: p.cardElevated,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: p.border),
                ),
                onSelected: widget.onPeriodChanged,
                itemBuilder: (_) => [
                  for (final per in CategoryPeriod.values)
                    PopupMenuItem(
                      value: per,
                      child: Text(
                        per.label,
                        style: TextStyle(
                          color: per == widget.period ? p.lime : p.textPrimary,
                          fontWeight: per == widget.period
                              ? FontWeight.w700
                              : FontWeight.w500,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.cardElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                        Text(
                          widget.period.displayLabel(
                            customRange: widget.customRange,
                          ),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      const SizedBox(width: 4),
                      Transform.rotate(
                        angle: math.pi / 2,
                        child: Icon(
                          Icons.chevron_right,
                          size: 15,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (widget.items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  widget.emptyMessage,
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              ),
            )
          else ...[
            // Animated donut + top summary legend row
            Row(
              children: [
                SizedBox(
                  width: 128,
                  height: 128,
                  child: AnimatedBuilder(
                    animation: _ringSweep,
                    builder: (context, _) {
                      return GestureDetector(
                        onTapUp: (details) => _handleRingTap(
                          details.localPosition,
                          const Size(128, 128),
                          total,
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CustomPaint(
                              size: const Size(128, 128),
                              painter: _AnimatedDonutPainter(
                                items: widget.items.take(6).toList(),
                                total: total,
                                sweepProgress: _ringSweep.value,
                                selectedId: _selectedCategoryId,
                                trackColor: p.cardElevated,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    centerLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: CountingMoneyText(
                                      target: centerAmount,
                                      symbol: widget.symbol,
                                      motionKey: widget.motionKey,
                                      showDecimals: false,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    children: [
                      for (final item in widget.items.take(4))
                        InkWell(
                          onTap: () => _toggleCategory(item.category.id),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 5,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: Color(item.category.color),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    item.category.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight:
                                          _selectedCategoryId == item.category.id
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${(item.pct * 100).round()}%',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color:
                                        _selectedCategoryId == item.category.id
                                            ? p.lime
                                            : p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Divider(color: p.border, height: 1),
            const SizedBox(height: 12),

            // Detailed expandable rows for every category
            for (var i = 0; i < widget.items.length; i++) ...[
              _CategoryExpandableRow(
                data: widget.items[i],
                symbol: widget.symbol,
                palette: p,
                motionKey: widget.motionKey,
                isExpanded: _selectedCategoryId == widget.items[i].category.id,
                showAllTransactions:
                    _showAllTx.contains(widget.items[i].category.id),
                onToggle: () => _toggleCategory(widget.items[i].category.id),
                onOpenFullDetails: () =>
                    _openCategoryDetailsSheet(widget.items[i]),
                onToggleShowAll: () {
                  setState(() {
                    final id = widget.items[i].category.id;
                    if (_showAllTx.contains(id)) {
                      _showAllTx.remove(id);
                    } else {
                      _showAllTx.add(id);
                    }
                  });
                },
              ),
              if (i < widget.items.length - 1) const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }

  void _handleRingTap(Offset pos, Size size, double total) {
    if (total <= 0 || widget.items.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final dx = pos.dx - center.dx;
    final dy = pos.dy - center.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 32 || dist > 64) {
      setState(() => _selectedCategoryId = null);
      return;
    }
    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;

    var acc = 0.0;
    final slices = widget.items.take(6).toList();
    final slicesTotal = slices.fold<double>(0, (s, e) => s + e.amount);
    if (slicesTotal <= 0) return;

    for (final item in slices) {
      final sweep = (item.amount / slicesTotal) * 2 * math.pi;
      if (angle >= acc && angle <= acc + sweep) {
        _toggleCategory(item.category.id);
        return;
      }
      acc += sweep;
    }
  }
}

class _AnimatedDonutPainter extends CustomPainter {
  final List<CategoryDetailData> items;
  final double total;
  final double sweepProgress;
  final String? selectedId;
  final Color trackColor;

  _AnimatedDonutPainter({
    required this.items,
    required this.total,
    required this.sweepProgress,
    required this.selectedId,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 14;
    const baseStroke = 16.0;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = baseStroke,
    );

    final shownTotal = items.fold<double>(0, (sum, e) => sum + e.amount);
    if (shownTotal <= 0) return;

    final gap = items.length > 1 ? 0.06 : 0.0;
    final maxSweep = 2 * math.pi * sweepProgress;
    var startAngle = -math.pi / 2;
    var drawn = 0.0;

    for (final item in items) {
      final rawSweep = (item.amount / shownTotal) * (2 * math.pi);
      final usableSweep = math.max(0.0, rawSweep - gap);
      final remaining = maxSweep - drawn;
      if (remaining <= 0) break;

      final currentSweep = math.min(usableSweep, remaining);
      final isSelected = selectedId == item.category.id;
      final dimmed = selectedId != null && !isSelected;
      final color = Color(item.category.color)
          .withValues(alpha: dimmed ? 0.35 : 1.0);

      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? baseStroke + 4 : baseStroke
        ..strokeCap = StrokeCap.round;

      if (currentSweep > 0.01) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          startAngle + gap / 2,
          currentSweep,
          false,
          paint,
        );
      }
      startAngle += rawSweep;
      drawn += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _AnimatedDonutPainter old) =>
      old.sweepProgress != sweepProgress ||
      old.selectedId != selectedId ||
      old.items != items;
}

class _CategoryExpandableRow extends StatelessWidget {
  final CategoryDetailData data;
  final String symbol;
  final AnalyticsPalette palette;
  final int motionKey;
  final bool isExpanded;
  final bool showAllTransactions;
  final VoidCallback onToggle;
  final VoidCallback onOpenFullDetails;
  final VoidCallback onToggleShowAll;

  const _CategoryExpandableRow({
    required this.data,
    required this.symbol,
    required this.palette,
    required this.motionKey,
    required this.isExpanded,
    required this.showAllTransactions,
    required this.onToggle,
    required this.onOpenFullDetails,
    required this.onToggleShowAll,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final catColor = Color(data.category.color);
    final budgetLimit = data.budget?.monthlyEquivalent ?? 0;
    final hasBudget = budgetLimit > 0;
    final budgetRatio =
        hasBudget ? (data.amount / budgetLimit).clamp(0.0, 1.5) : 0.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: isExpanded ? p.cardElevated : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isExpanded
              ? catColor.withValues(alpha: 0.45)
              : p.border.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Column(
                children: [
                  Row(
                    children: [
                      CategoryAvatar(
                        icon: data.category.icon,
                        color: catColor,
                        size: 36,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data.category.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${data.count} ${data.count == 1 ? 'transaction' : 'transactions'} · ${(data.pct * 100).round()}%',
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            MoneyFormat.money(data.amount, symbol: symbol),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedRotation(
                            turns: isExpanded ? -0.25 : 0.25,
                            duration: const Duration(milliseconds: 200),
                            child: Icon(
                              Icons.chevron_right,
                              size: 16,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TweenAnimationBuilder<double>(
                    key: ValueKey('${data.category.id}_$motionKey'),
                    tween: Tween<double>(begin: 0, end: data.pct.clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 800),
                    curve: Curves.easeOutCubic,
                    builder: (context, val, _) {
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: val,
                          minHeight: 5,
                          backgroundColor: p.isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : p.border.withValues(alpha: 0.5),
                          valueColor: AlwaysStoppedAnimation<Color>(catColor),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // Expandable category summary & transaction history preview
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: isExpanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(color: p.border, height: 1),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _DetailMetricTile(
                                label: 'Average',
                                value: MoneyFormat.compact(
                                  data.average,
                                  symbol: symbol,
                                ),
                                palette: p,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _DetailMetricTile(
                                label: 'Largest',
                                value: MoneyFormat.compact(
                                  data.largest,
                                  symbol: symbol,
                                ),
                                palette: p,
                              ),
                            ),
                            if (hasBudget) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _DetailMetricTile(
                                  label: 'Budget used',
                                  value: '${(budgetRatio * 100).round()}%',
                                  valueColor: budgetRatio > 1.0
                                      ? p.coral
                                      : p.lime,
                                  palette: p,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (hasBudget) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Budget limit: ${MoneyFormat.money(budgetLimit, symbol: symbol)} / month',
                            style: TextStyle(
                              fontSize: 11,
                              color: budgetRatio > 1.0 ? p.coral : p.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Transactions in ${data.category.name}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: onOpenFullDetails,
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: p.isDark
                                      ? p.lime.withValues(alpha: 0.16)
                                      : AppColors.primary.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.open_in_new,
                                      size: 12,
                                      color: p.isDark
                                          ? p.lime
                                          : AppColors.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Summary & history',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.isDark
                                            ? p.lime
                                            : AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final tx in (showAllTransactions
                            ? data.transactions
                            : data.transactions.take(5)))
                          InkWell(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => AddTransactionScreen(edit: tx),
                              ),
                            ),
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 6,
                                horizontal: 4,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tx.note.isNotEmpty
                                              ? tx.note
                                              : data.category.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          '${MoneyFormat.shortDay(tx.dateTime)} · ${MoneyFormat.time(tx.dateTime)}',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    MoneyFormat.money(tx.amount, symbol: symbol),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.chevron_right,
                                    size: 15,
                                    color: p.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (data.transactions.length > 5)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: onToggleShowAll,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                showAllTransactions
                                    ? 'Show fewer'
                                    : 'Show all ${data.transactions.length} transactions',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: p.isDark ? p.lime : AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Dedicated Category Details sheet showing:
/// - Period switcher (`Today`, `This week`, `This month`, `This year`, `All time`)
/// - Category Summary (total, share, count, average, largest, smallest, budget,
///   and per-wallet breakdown)
/// - Full Transaction History for that category.
class _CategoryDetailsSheet extends StatefulWidget {
  final Category category;
  final CategoryPeriod initialPeriod;
  final DateTimeRange? initialCustomRange;
  final bool isIncomeMode;
  final String symbol;

  const _CategoryDetailsSheet({
    required this.category,
    required this.initialPeriod,
    this.initialCustomRange,
    required this.isIncomeMode,
    required this.symbol,
  });

  @override
  State<_CategoryDetailsSheet> createState() => _CategoryDetailsSheetState();
}

class _CategoryDetailsSheetState extends State<_CategoryDetailsSheet> {
  late CategoryPeriod _period;
  DateTimeRange? _customRange;

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    _customRange = widget.initialCustomRange;
  }

  Future<void> _pickPeriod(CategoryPeriod per) async {
    if (per == CategoryPeriod.custom) {
      final picked = await pickCategoryDateRange(context, _customRange);
      if (picked != null && mounted) {
        setState(() {
          _customRange = picked;
          _period = CategoryPeriod.custom;
        });
      }
      return;
    }
    setState(() => _period = per);
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final p = AnalyticsPalette.of(context);
    final now = DateTime.now();
    final start = _period.startFor(now, customRange: _customRange);
    final end = _period.endFor(now, customRange: _customRange);
    final targetType = widget.isIncomeMode ? TxType.income : TxType.expense;

    // Collect transactions for this category and overall period total for share %.
    var overallPeriodTotal = 0.0;
    final catTxs = <TxRecord>[];
    for (final tx in vm.transactions) {
      if (tx.type != targetType) continue;
      if (start != null && tx.dateTime.isBefore(start)) continue;
      if (tx.dateTime.isAfter(end)) continue;
      overallPeriodTotal += tx.amount;
      if (tx.categoryId == widget.category.id) {
        catTxs.add(tx);
      }
    }
    catTxs.sort((a, b) => b.dateTime.compareTo(a.dateTime));

    final catTotal = catTxs.fold<double>(0, (s, t) => s + t.amount);
    final sharePct =
        overallPeriodTotal > 0 ? (catTotal / overallPeriodTotal) * 100 : 0.0;
    final avg = catTxs.isNotEmpty ? catTotal / catTxs.length : 0.0;
    final largest = catTxs.fold<double>(0, (m, t) => t.amount > m ? t.amount : m);
    final smallest = catTxs.isEmpty
        ? 0.0
        : catTxs.fold<double>(
            catTxs.first.amount,
            (m, t) => t.amount < m ? t.amount : m,
          );
    final budget =
        widget.isIncomeMode ? null : vm.budgetForCategory(widget.category.id);
    final budgetLimit = budget?.monthlyEquivalent ?? 0;

    // Breakdown by wallet for this category
    final walletTotals = <String, double>{};
    for (final tx in catTxs) {
      walletTotals[tx.walletId] = (walletTotals[tx.walletId] ?? 0) + tx.amount;
    }
    final walletEntries = walletTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final catColor = Color(widget.category.color);

    return Container(
      decoration: BoxDecoration(
        color: p.bg,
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
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Header with category avatar, name, and close button
              Row(
                children: [
                  CategoryAvatar(
                    icon: widget.category.icon,
                    color: catColor,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.category.name,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          '${widget.isIncomeMode ? 'Income' : 'Expense'} category summary',
                          style: TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, color: p.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Period pills inside the sheet
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final per in CategoryPeriod.values) ...[
                      GestureDetector(
                        onTap: () => _pickPeriod(per),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _period == per
                                ? (p.isDark ? p.lime : AppColors.primary)
                                : p.card,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _period == per
                                  ? (p.isDark ? p.lime : AppColors.primary)
                                  : p.border,
                            ),
                          ),
                          child: Text(
                            per == CategoryPeriod.custom &&
                                    _period == CategoryPeriod.custom
                                ? per.displayLabel(customRange: _customRange)
                                : per.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _period == per
                                  ? (p.isDark ? p.limeInk : Colors.white)
                                  : p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Category Summary Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Category summary · ${_period.displayLabel(customRange: _customRange)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            MoneyFormat.money(catTotal, symbol: widget.symbol),
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: catColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${sharePct.round()}% of total',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: catColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _DetailMetricTile(
                            label: 'Transactions',
                            value: '${catTxs.length}',
                            palette: p,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _DetailMetricTile(
                            label: 'Average',
                            value: MoneyFormat.compact(
                              avg,
                              symbol: widget.symbol,
                            ),
                            palette: p,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _DetailMetricTile(
                            label: 'Largest',
                            value: MoneyFormat.compact(
                              largest,
                              symbol: widget.symbol,
                            ),
                            palette: p,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _DetailMetricTile(
                            label: 'Smallest',
                            value: MoneyFormat.compact(
                              smallest,
                              symbol: widget.symbol,
                            ),
                            palette: p,
                          ),
                        ),
                      ],
                    ),
                    if (budgetLimit > 0) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Monthly budget: ${MoneyFormat.money(budgetLimit, symbol: widget.symbol)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                    if (walletEntries.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Divider(color: p.border, height: 1),
                      const SizedBox(height: 10),
                      Text(
                        'By wallet',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final w in walletEntries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Icon(
                                Icons.account_balance_wallet_outlined,
                                size: 14,
                                color: p.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  vm.walletById(w.key).name,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                MoneyFormat.money(
                                  w.value,
                                  symbol: widget.symbol,
                                ),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Category Transaction History
              Text(
                'Transaction history (${catTxs.length})',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              if (catTxs.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    'No ${widget.category.name} transactions in ${_period.label.toLowerCase()}.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < catTxs.length; i++) ...[
                        InkWell(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  AddTransactionScreen(edit: catTxs[i]),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(16),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        catTxs[i].note.isNotEmpty
                                            ? catTxs[i].note
                                            : widget.category.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${vm.walletById(catTxs[i].walletId).name} · ${MoneyFormat.shortDay(catTxs[i].dateTime)}, ${MoneyFormat.time(catTxs[i].dateTime)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  MoneyFormat.money(
                                    catTxs[i].amount,
                                    symbol: widget.symbol,
                                  ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right,
                                  size: 16,
                                  color: p.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (i < catTxs.length - 1)
                          Divider(
                            height: 1,
                            indent: 14,
                            endIndent: 14,
                            color: p.border.withValues(alpha: 0.7),
                          ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final AnalyticsPalette palette;

  const _DetailMetricTile({
    required this.label,
    required this.value,
    this.valueColor,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: palette.cardElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, color: palette.textSecondary),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: valueColor ?? palette.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
