import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../format/money_format.dart';
import 'analytics_widgets.dart';

/// Which slice of Analytics is currently selected by the top filter pills.
enum AnalyticsFilter {
  all('All'),
  income('Income'),
  expense('Expense'),
  savings('Savings');

  const AnalyticsFilter(this.label);
  final String label;
}

/// Time span shown by the Analytics wave graph (`Week`, `Month`, or `6 months`).
enum WaveRange {
  week('Week'),
  month('Month'),
  sixMonths('6 Months');

  const WaveRange(this.label);
  final String label;
}

/// One point's aggregated income and expense totals used by the Analytics
/// wave chart and the Income vs Expense bar chart.
class MonthlyCashflow {
  final DateTime month;
  final String label;
  final double income;
  final double expense;

  const MonthlyCashflow({
    required this.month,
    required this.label,
    required this.income,
    required this.expense,
  });

  double get net => income - expense;
}

/// Smooth dual-wave spline chart inspired by the reference design:
/// - Neon-lime curve (`income`) and soft-lavender curve (`expense`), both with
///   fading area gradients underneath.
/// - Progressive left-to-right + vertical rise motion whenever [motionKey],
///   [filter], or the point series changes.
/// - Interactive vertical spotlight beam, glowing dot, and floating pill value
///   callout that glide to whichever point the user taps or drags onto,
///   notifying [onSelectIndex] so the summary cards update in real time.
class AnalyticsWaveChart extends StatefulWidget {
  final List<MonthlyCashflow> months;
  final AnalyticsFilter filter;
  final String symbol;
  final int motionKey;

  /// Index currently selected by tapping or dragging, or null for overview.
  final int? selectedIndex;

  /// Fired whenever the user taps or drags across the chart to inspect a point.
  final ValueChanged<int>? onSelectIndex;

  const AnalyticsWaveChart({
    super.key,
    required this.months,
    required this.filter,
    required this.symbol,
    required this.motionKey,
    this.selectedIndex,
    this.onSelectIndex,
  });

  @override
  State<AnalyticsWaveChart> createState() => _AnalyticsWaveChartState();
}

class _AnalyticsWaveChartState extends State<AnalyticsWaveChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curveProgress;
  late int _localIndex;

  @override
  void initState() {
    super.initState();
    _localIndex = widget.selectedIndex ??
        (widget.months.isEmpty ? 0 : widget.months.length - 1);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    _curveProgress = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant AnalyticsWaveChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != null) {
      _localIndex = widget.selectedIndex!;
    } else if (_localIndex >= widget.months.length) {
      _localIndex = math.max(0, widget.months.length - 1);
    }
    if (widget.motionKey != oldWidget.motionKey ||
        widget.filter != oldWidget.filter ||
        widget.months.length != oldWidget.months.length) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _selectAtDx(double dx, double width) {
    if (widget.months.isEmpty || width <= 0) return;
    final count = widget.months.length;
    if (count == 1) return;
    final step = width / (count - 1);
    final idx = (dx / step).round().clamp(0, count - 1);
    if (idx != _localIndex || widget.selectedIndex == null) {
      setState(() => _localIndex = idx);
      widget.onSelectIndex?.call(idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AnalyticsPalette.of(context);
    if (widget.months.isEmpty) {
      return const SizedBox(height: 170);
    }

    final activeIdx = (widget.selectedIndex ?? _localIndex)
        .clamp(0, widget.months.length - 1);
    final selectedPoint = widget.months[activeIdx];
    final showIncome = widget.filter != AnalyticsFilter.expense;
    final showExpense = widget.filter != AnalyticsFilter.income;

    // Decide which curve carries the primary glowing dot & pill callout.
    // On `All`, show the selected point's expense when it's larger or income is 0,
    // or show income when income is present — matching the active highlight.
    final pillIsExpense = widget.filter == AnalyticsFilter.expense ||
        (widget.filter == AnalyticsFilter.all &&
            selectedPoint.income == 0 &&
            selectedPoint.expense > 0);
    final pillAmount = pillIsExpense ? selectedPoint.expense : selectedPoint.income;
    final pillColor = pillIsExpense ? p.lavender : p.lime;
    final pillInk = pillIsExpense ? p.lavenderInk : p.limeInk;

    // Thin out bottom x-axis labels when showing 30-day Month series so labels never collide.
    final count = widget.months.length;
    final labelStep = count > 10 ? (count / 6).ceil() : 1;

    return Column(
      children: [
        SizedBox(
          height: 178,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              const chartTop = 44.0;
              const chartBottom = 158.0;
              final dxStep = count > 1 ? width / (count - 1) : 0.0;

              double maxVal = 0;
              for (final m in widget.months) {
                if (showIncome && m.income > maxVal) maxVal = m.income;
                if (showExpense && m.expense > maxVal) maxVal = m.expense;
              }
              final hasData = maxVal > 0;
              if (!hasData) maxVal = 1;

              double yFor(double value) {
                final norm = (value / maxVal).clamp(0.0, 1.0);
                return lerpDouble(chartBottom - 16, chartTop + 14, norm)!;
              }

              final incomePoints = [
                for (var i = 0; i < count; i++)
                  Offset(
                    count == 1 ? width / 2 : i * dxStep,
                    hasData
                        ? yFor(widget.months[i].income)
                        : chartBottom - 28 - math.sin(i * 1.1) * 10,
                  ),
              ];
              final expensePoints = [
                for (var i = 0; i < count; i++)
                  Offset(
                    count == 1 ? width / 2 : i * dxStep,
                    hasData
                        ? yFor(widget.months[i].expense)
                        : chartBottom - 44 - math.cos(i * 1.1) * 8,
                  ),
              ];

              final activePoints = pillIsExpense ? expensePoints : incomePoints;
              final activePt = activePoints[activeIdx];

              const pillEstimatedWidth = 98.0;
              final pillLeft = (activePt.dx - pillEstimatedWidth / 2)
                  .clamp(4.0, math.max(4.0, width - pillEstimatedWidth - 4.0))
                  .toDouble();

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _selectAtDx(d.localPosition.dx, width),
                onHorizontalDragStart: (d) =>
                    _selectAtDx(d.localPosition.dx, width),
                onHorizontalDragUpdate: (d) =>
                    _selectAtDx(d.localPosition.dx, width),
                child: AnimatedBuilder(
                  animation: _curveProgress,
                  builder: (context, _) {
                    final t = _curveProgress.value;
                    final badgeOpacity = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
                    final badgeScale = lerpDouble(0.84, 1.0, badgeOpacity)!;

                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _WavePainter(
                              incomePoints: incomePoints,
                              expensePoints: expensePoints,
                              showIncome: showIncome,
                              showExpense: showExpense,
                              activeIndex: activeIdx,
                              activePoint: activePt,
                              progress: t,
                              baselineY: chartBottom,
                              palette: p,
                              pillColor: pillColor,
                              hasData: hasData,
                            ),
                          ),
                        ),
                        // Floating value pill positioned directly above the active dot.
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          left: pillLeft,
                          top: math.max(0.0, activePt.dy - 46),
                          child: Opacity(
                            opacity: badgeOpacity,
                            child: Transform.scale(
                              scale: badgeScale,
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 74,
                                  maxWidth: 132,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: pillColor,
                                  borderRadius: BorderRadius.circular(999),
                                  boxShadow: [
                                    BoxShadow(
                                      color: pillColor.withValues(alpha: 0.35),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Text(
                                  '${selectedPoint.label}: ${MoneyFormat.compact(pillAmount, symbol: widget.symbol)}',
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: pillInk,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        // Interactive bottom labels; thinned automatically for 30-day Month view.
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < count; i++)
              if ((count - 1 - i) % labelStep == 0)
                GestureDetector(
                  onTap: () {
                    setState(() => _localIndex = i);
                    widget.onSelectIndex?.call(i);
                  },
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 180),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            i == activeIdx ? FontWeight.w700 : FontWeight.w500,
                        color: i == activeIdx ? p.lime : p.textSecondary,
                      ),
                      child: Text(widget.months[i].label),
                    ),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<Offset> incomePoints;
  final List<Offset> expensePoints;
  final bool showIncome;
  final bool showExpense;
  final int activeIndex;
  final Offset activePoint;
  final double progress;
  final double baselineY;
  final AnalyticsPalette palette;
  final Color pillColor;
  final bool hasData;

  _WavePainter({
    required this.incomePoints,
    required this.expensePoints,
    required this.showIncome,
    required this.showExpense,
    required this.activeIndex,
    required this.activePoint,
    required this.progress,
    required this.baselineY,
    required this.palette,
    required this.pillColor,
    required this.hasData,
  });

  @override
  void paint(Canvas canvas, Size size) {
    List<Offset> animate(List<Offset> raw) => [
          for (final pt in raw)
            Offset(pt.dx, lerpDouble(baselineY - 10, pt.dy, progress)!),
        ];

    final animatedActive = Offset(
      activePoint.dx,
      lerpDouble(baselineY - 10, activePoint.dy, progress)!,
    );

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, 0, size.width * progress.clamp(0.02, 1.0), size.height),
    );

    // Draw Expense (lavender) wave first so Income (lime) sits cleanly on top.
    if (showExpense && expensePoints.isNotEmpty) {
      _drawWave(
        canvas,
        size,
        animate(expensePoints),
        color: palette.lavender,
        strokeWidth: showIncome ? 2.0 : 2.6,
        fillTopAlpha: showIncome ? 0.14 : 0.24,
      );
    }

    if (showIncome && incomePoints.isNotEmpty) {
      _drawWave(
        canvas,
        size,
        animate(incomePoints),
        color: palette.lime,
        strokeWidth: 2.5,
        fillTopAlpha: 0.22,
      );
    }

    canvas.restore();

    // Vertical spotlight column + glowing dot on the active point.
    if (progress > 0.35) {
      final spotAlpha = ((progress - 0.35) / 0.65).clamp(0.0, 1.0);
      final beamRect = Rect.fromLTWH(
        animatedActive.dx - 16,
        animatedActive.dy,
        32,
        math.max(0, baselineY - animatedActive.dy),
      );
      final beamPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            pillColor.withValues(alpha: 0.28 * spotAlpha),
            pillColor.withValues(alpha: 0.0),
          ],
        ).createShader(beamRect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(beamRect, const Radius.circular(12)),
        beamPaint,
      );

      canvas.drawCircle(
        animatedActive,
        10,
        Paint()..color = pillColor.withValues(alpha: 0.26 * spotAlpha),
      );
      canvas.drawCircle(
        animatedActive,
        5,
        Paint()..color = pillColor.withValues(alpha: spotAlpha),
      );
      canvas.drawCircle(
        animatedActive,
        2.5,
        Paint()..color = Colors.white.withValues(alpha: spotAlpha),
      );
    }
  }

  void _drawWave(
    Canvas canvas,
    Size size,
    List<Offset> pts, {
    required Color color,
    required double strokeWidth,
    required double fillTopAlpha,
  }) {
    final path = _smoothPath(pts);

    final fillPath = Path.from(path)
      ..lineTo(pts.last.dx, baselineY)
      ..lineTo(pts.first.dx, baselineY)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: hasData ? fillTopAlpha : 0.08),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, baselineY));
    canvas.drawPath(fillPath, fillPaint);

    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 3
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: hasData ? 0.95 : 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );
  }

  Path _smoothPath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.progress != progress ||
      old.activeIndex != activeIndex ||
      old.showIncome != showIncome ||
      old.showExpense != showExpense ||
      old.incomePoints != incomePoints ||
      old.expensePoints != expensePoints ||
      old.palette.isDark != palette.isDark;
}
