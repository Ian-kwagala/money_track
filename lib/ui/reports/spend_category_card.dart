import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/budget.dart';
import '../../models/category.dart';
import '../../models/transaction.dart';
import '../add_transaction/add_transaction_screen.dart';
import '../format/money_format.dart';
import '../widgets/category_avatar.dart';
import 'analytics_widgets.dart';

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
}

/// Interactive category breakdown card with:
/// - Animated multi-segment donut ring that sweeps in on load / tab change.
/// - Real-time counting total (or selected category total) in the donut center.
/// - Tappable category rows that smoothly expand to reveal per-category details:
///   transaction count, average amount, largest transaction, budget progress
///   (if configured), and the underlying transactions list.
class SpendCategoryCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<CategoryDetailData> items;
  final String symbol;
  final int motionKey;
  final String emptyMessage;

  const SpendCategoryCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.items,
    required this.symbol,
    required this.motionKey,
    this.emptyMessage = 'No spending recorded this month',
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

  /// Tracks categories whose full transaction list (beyond 5 rows) is expanded.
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
    if (widget.motionKey != oldWidget.motionKey) {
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
              if (widget.items.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.cardElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    'Tap category for details',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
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
      // Tapping the center resets selection to Total.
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

    // Subtle background ring track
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
  final VoidCallback onToggleShowAll;

  const _CategoryExpandableRow({
    required this.data,
    required this.symbol,
    required this.palette,
    required this.motionKey,
    required this.isExpanded,
    required this.showAllTransactions,
    required this.onToggle,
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
          color: isExpanded ? catColor.withValues(alpha: 0.45) : p.border.withValues(alpha: 0.55),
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
                            turns: isExpanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 200),
                            child: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Animated share bar (or budget usage bar when a budget exists)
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

          // Expandable category details panel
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
                        // Quick per-category metrics row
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
                        Text(
                          'Transactions in ${data.category.name}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.textSecondary,
                          ),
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
                                    Icons.chevron_right_rounded,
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
                                  color: p.isDark ? p.lime : p.lavenderDeep,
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
        color: palette.card,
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
