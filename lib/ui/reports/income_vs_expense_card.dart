import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../services/balance_history.dart';
import '../format/money_format.dart';
import 'analytics_wave_chart.dart';
import 'analytics_widgets.dart';

/// Upgraded Income vs Expense card for the last 6 months:
/// - Staggered left-to-right bar growth animation on load or [motionKey] replay.
/// - Gradient capsule bars matching the Analytics lime (income) & lavender
///   (expense) palette.
/// - Interactive month tap/drag highlighting with an inline breakdown banner
///   showing Income, Expense, and Net cashflow for the chosen month.
class IncomeVsExpenseCard extends StatefulWidget {
  final List<MonthlyCashflow> monthly;
  final String symbol;
  final int motionKey;

  const IncomeVsExpenseCard({
    super.key,
    required this.monthly,
    required this.symbol,
    required this.motionKey,
  });

  @override
  State<IncomeVsExpenseCard> createState() => _IncomeVsExpenseCardState();
}

class _IncomeVsExpenseCardState extends State<IncomeVsExpenseCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int? _selectedIndex;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant IncomeVsExpenseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motionKey != oldWidget.motionKey) {
      _controller.forward(from: 0);
    }
    if (_selectedIndex != null && _selectedIndex! >= widget.monthly.length) {
      _selectedIndex = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AnalyticsPalette.of(context);
    final totalIncome = widget.monthly.fold<double>(0, (s, m) => s + m.income);
    final totalExpense = widget.monthly.fold<double>(0, (s, m) => s + m.expense);
    final totalNet = totalIncome - totalExpense;
    final hasAny = totalIncome > 0 || totalExpense > 0;

    final barAxis = niceAxis([
      0,
      for (final m in widget.monthly) ...[m.income, m.expense],
    ]);

    final activeMonth = (_selectedIndex != null &&
            _selectedIndex! >= 0 &&
            _selectedIndex! < widget.monthly.length)
        ? widget.monthly[_selectedIndex!]
        : null;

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
          // Header + net badge
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Income vs expense',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.monthly.isNotEmpty
                          ? 'Last ${widget.monthly.length} months · Tap any bar'
                          : 'No data yet',
                      style: TextStyle(fontSize: 11, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              if (hasAny)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: (totalNet >= 0 ? p.lime : p.coral)
                        .withValues(alpha: p.isDark ? 0.16 : 0.22),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Net ${totalNet >= 0 ? '+' : ''}${MoneyFormat.compactSigned(totalNet, symbol: widget.symbol)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: totalNet >= 0
                          ? (p.isDark ? p.lime : const Color(0xFF15803D))
                          : p.coral,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Legend + active month callout strip
          Row(
            children: [
              _LegendDot(color: p.lime, label: 'Income', palette: p),
              const SizedBox(width: 14),
              _LegendDot(color: p.lavender, label: 'Expense', palette: p),
              const Spacer(),
              if (activeMonth != null)
                GestureDetector(
                  onTap: () => setState(() => _selectedIndex = null),
                  child: Text(
                    'Clear',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                ),
            ],
          ),

          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: activeMonth != null
                ? Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: p.cardElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Text(
                          activeMonth.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: p.lime,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'In ${MoneyFormat.compact(activeMonth.income, symbol: widget.symbol)}  ·  Out ${MoneyFormat.compact(activeMonth.expense, symbol: widget.symbol)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${activeMonth.net >= 0 ? '+' : ''}${MoneyFormat.compactSigned(activeMonth.net, symbol: widget.symbol)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: activeMonth.net >= 0
                                ? (p.isDark ? p.lime : const Color(0xFF15803D))
                                : p.coral,
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),

          const SizedBox(height: 16),

          if (!hasAny)
            SizedBox(
              height: 160,
              child: Center(
                child: Text(
                  'No transactions recorded yet',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              ),
            )
          else
            SizedBox(
              height: 178,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return BarChart(
                    BarChartData(
                      minY: 0,
                      maxY: barAxis.max,
                      alignment: BarChartAlignment.spaceAround,
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipColor: (_) => p.cardElevated,
                          tooltipBorder: BorderSide(color: p.border),
                          tooltipPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          getTooltipItem: (group, groupIndex, rod, rodIndex) {
                            final m = widget.monthly[group.x.toInt()];
                            final isIncome = rodIndex == 0;
                            return BarTooltipItem(
                              '${m.label} ${isIncome ? 'Income' : 'Expense'}\n',
                              TextStyle(
                                color: p.textSecondary,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                              children: [
                                TextSpan(
                                  text: MoneyFormat.money(
                                    isIncome ? m.income : m.expense,
                                    symbol: widget.symbol,
                                  ),
                                  style: TextStyle(
                                    color: isIncome ? p.lime : p.lavender,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        touchCallback: (event, response) {
                          if (event is FlTapUpEvent &&
                              response?.spot != null) {
                            final idx = response!.spot!.touchedBarGroupIndex;
                            setState(() {
                              _selectedIndex =
                                  _selectedIndex == idx ? null : idx;
                            });
                          }
                        },
                      ),
                      barGroups: [
                        for (var i = 0; i < widget.monthly.length; i++)
                          _buildGroup(i, barAxis.max, p),
                      ],
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: barAxis.interval,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: p.border.withValues(alpha: 0.7),
                          strokeWidth: 1,
                          dashArray: [4, 4],
                        ),
                      ),
                      titlesData: FlTitlesData(
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 52,
                            interval: barAxis.interval,
                            getTitlesWidget: (v, _) => Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Text(
                                MoneyFormat.compact(v, symbol: widget.symbol),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 26,
                            getTitlesWidget: (v, _) {
                              final i = v.toInt();
                              if (i < 0 || i >= widget.monthly.length) {
                                return const SizedBox.shrink();
                              }
                              final isSel = _selectedIndex == i;
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  widget.monthly[i].label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSel
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: isSel ? p.lime : p.textSecondary,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  BarChartGroupData _buildGroup(int index, double maxY, AnalyticsPalette p) {
    final m = widget.monthly[index];
    // Stagger each month smoothly from left to right.
    final start = (index * 0.08).clamp(0.0, 0.42);
    final end = math.min(1.0, start + 0.58);
    final t = Curves.easeOutCubic.transform(
      ((_controller.value - start) / (end - start)).clamp(0.0, 1.0),
    );

    final isSelected = _selectedIndex == index;
    final dimmed = _selectedIndex != null && !isSelected;
    final alpha = dimmed ? 0.36 : 1.0;

    return BarChartGroupData(
      x: index,
      barsSpace: 5,
      barRods: [
        BarChartRodData(
          toY: m.income * t,
          width: isSelected ? 14 : 12,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              p.lime.withValues(alpha: alpha),
              p.lime.withValues(alpha: 0.45 * alpha),
            ],
          ),
          backDrawRodData: BackgroundBarChartRodData(
            show: isSelected,
            toY: maxY,
            color: p.lime.withValues(alpha: 0.06),
          ),
        ),
        BarChartRodData(
          toY: m.expense * t,
          width: isSelected ? 14 : 12,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              p.lavender.withValues(alpha: alpha),
              p.lavenderDeep.withValues(alpha: 0.45 * alpha),
            ],
          ),
          backDrawRodData: BackgroundBarChartRodData(
            show: isSelected,
            toY: maxY,
            color: p.lavender.withValues(alpha: 0.06),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  final AnalyticsPalette palette;

  const _LegendDot({
    required this.color,
    required this.label,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: palette.textSecondary,
          ),
        ),
      ],
    );
  }
}
