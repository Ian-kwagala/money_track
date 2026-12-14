import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/savings_goal.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../format/money_format.dart';
import '../format/money_input.dart';
import '../goals/goal_details_screen.dart';
import '../goals/goal_funds_dialog.dart';
import '../theme/app_theme.dart';
import 'analytics_widgets.dart';

enum _PlanSort {
  progress('Progress'),
  deadline('Deadline'),
  amount('Amount');

  const _PlanSort(this.label);
  final String label;
}

/// Saving Plans view matching the right-hand screen in the reference design:
/// - Animated multi-segment glowing ring with `Total Savings` counting in
///   real time in the center.
/// - `My Saving Plans` list with sort selector, rounded progress bars,
///   due dates, and full goal management actions (tap to open details, add or
///   reduce funds, edit, pause/resume, delete).
/// - Prominent neon-lime `+ New Saving Plans` pill button.
class SavingPlansView extends StatefulWidget {
  final int motionKey;
  final bool showBottomSpacer;

  const SavingPlansView({
    super.key,
    required this.motionKey,
    this.showBottomSpacer = true,
  });

  @override
  State<SavingPlansView> createState() => _SavingPlansViewState();
}

class _SavingPlansViewState extends State<SavingPlansView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ringController;
  late final Animation<double> _ringSweep;
  _PlanSort _sort = _PlanSort.progress;
  String? _highlightedGoalId;

  @override
  void initState() {
    super.initState();
    _ringController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    _ringSweep = CurvedAnimation(
      parent: _ringController,
      curve: Curves.easeOutCubic,
    );
    _ringController.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant SavingPlansView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motionKey != oldWidget.motionKey) {
      _ringController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ringController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final p = AnalyticsPalette.of(context);
    final symbol = vm.settings.currencySymbol;
    final goals = [...vm.savingsGoals];

    final totalSaved = goals.fold<double>(0, (sum, g) => sum + g.currentAmount);
    final totalTarget = goals.fold<double>(0, (sum, g) => sum + g.targetAmount);
    final overallPct =
        totalTarget > 0 ? ((totalSaved / totalTarget) * 100).clamp(0.0, 999.0) : 0.0;

    // Sort goals according to the active filter pill (`Progress` by default).
    goals.sort((a, b) {
      switch (_sort) {
        case _PlanSort.progress:
          final pa = a.targetAmount > 0 ? a.currentAmount / a.targetAmount : 0.0;
          final pb = b.targetAmount > 0 ? b.currentAmount / b.targetAmount : 0.0;
          return pb.compareTo(pa);
        case _PlanSort.deadline:
          return a.deadline.compareTo(b.deadline);
        case _PlanSort.amount:
          return b.targetAmount.compareTo(a.targetAmount);
      }
    });

    final ringColors = p.ringPalette;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        // Glowing multi-color segmented ring with real-time counting total.
        Center(
          child: SizedBox(
            width: 228,
            height: 228,
            child: AnimatedBuilder(
              animation: _ringSweep,
              builder: (context, _) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(228, 228),
                      painter: _SavingPlansRingPainter(
                        goals: goals,
                        palette: p,
                        colors: ringColors,
                        sweepProgress: _ringSweep.value,
                        highlightedGoalId: _highlightedGoalId,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Total Savings',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: CountingMoneyText(
                              target: totalSaved,
                              symbol: symbol,
                              motionKey: widget.motionKey,
                              style: TextStyle(
                                fontSize: 27,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CountingPercentText(
                                target: overallPct,
                                motionKey: widget.motionKey,
                                decimals: 1,
                                prefix: '+',
                                suffix: '% ↑',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.isDark ? p.lime : AppColors.success,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 24),

        // Section header + sort dropdown (`Progress v`)
        Row(
          children: [
            Expanded(
              child: Text(
                'My Saving Plans',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
            PopupMenuButton<_PlanSort>(
              color: p.cardElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: p.border),
              ),
              onSelected: (s) => setState(() => _sort = s),
              itemBuilder: (_) => [
                for (final s in _PlanSort.values)
                  PopupMenuItem(
                    value: s,
                    child: Text(
                      s.label,
                      style: TextStyle(
                        color: s == _sort ? p.lime : p.textPrimary,
                        fontWeight:
                            s == _sort ? FontWeight.w700 : FontWeight.w500,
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
                      _sort.label,
                      style: TextStyle(
                        fontSize: 13,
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
        const SizedBox(height: 12),

        if (goals.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: p.cardElevated,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.flag_outlined, color: p.lime, size: 24),
                ),
                const SizedBox(height: 12),
                Text(
                  'No saving plans yet',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Create a saving plan for a trip, gadget, or emergency fund and watch your progress ring grow.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < goals.length; i++) ...[
            _SavingPlanCard(
              goal: goals[i],
              accentColor: goals[i].isPaused
                  ? p.textSecondary
                  : ringColors[i % ringColors.length],
              symbol: symbol,
              palette: p,
              motionKey: widget.motionKey,
              isHighlighted: _highlightedGoalId == goals[i].id,
              onTap: () {
                setState(() => _highlightedGoalId = goals[i].id);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GoalDetailsScreen(goal: goals[i]),
                  ),
                );
              },
              onAddFunds: () =>
                  showGoalFundsDialog(context, goals[i], adding: true),
              onReduceFunds: () =>
                  showGoalFundsDialog(context, goals[i], adding: false),
              onEdit: () => _editGoalDialog(context, vm, goals[i]),
              onTogglePaused: () {
                goals[i].isPaused = !goals[i].isPaused;
                vm.updateSavingsGoal(goals[i]);
              },
              onDelete: () => _confirmDeleteGoal(context, vm, goals[i]),
            ),
            const SizedBox(height: 12),
          ],

        const SizedBox(height: 10),
        // Prominent neon-lime pill CTA button matching the right screenshot.
        Center(
          child: SizedBox(
            width: 228,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: () => showCreateSavingPlanDialog(context, vm),
              style: ElevatedButton.styleFrom(
                backgroundColor: p.lime,
                foregroundColor: p.limeInk,
                elevation: 0,
                shape: const StadiumBorder(),
              ),
              icon: Icon(Icons.add_circle_outline, size: 20, color: p.limeInk),
              label: Text(
                'New Saving Plans',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: p.limeInk,
                ),
              ),
            ),
          ),
        ),
        if (widget.showBottomSpacer) const SizedBox(height: 96),
      ],
    );
  }
}

/// Shared create-goal dialog used by both Analytics -> Savings and GoalsScreen.
Future<void> showCreateSavingPlanDialog(
  BuildContext context,
  TrackerViewModel vm,
) async {
  final nameController = TextEditingController();
  final targetController = TextEditingController();
  final currentController = TextEditingController();
  final date = await showDatePicker(
    context: context,
    initialDate: DateTime.now().add(const Duration(days: 30)),
    firstDate: DateTime.now().subtract(const Duration(days: 365)),
    lastDate: DateTime.now().add(const Duration(days: 3650)),
  );
  if (date == null || !context.mounted) return;

  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Create savings goal'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Goal name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: targetController,
              keyboardType: MoneyInput.keyboardType,
              inputFormatters: MoneyInput.formatters,
              decoration: const InputDecoration(labelText: 'Target amount'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: currentController,
              keyboardType: MoneyInput.keyboardType,
              inputFormatters: MoneyInput.formatters,
              decoration: const InputDecoration(labelText: 'Current amount'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, {
            'name': nameController.text.trim(),
            'target': MoneyInput.parse(targetController.text) ?? 0,
            'current': MoneyInput.parse(currentController.text) ?? 0,
            'deadline': date,
          }),
          child: const Text('Save'),
        ),
      ],
    ),
  );

  if (result == null || (result['name'] as String).isEmpty) return;

  final goal = SavingsGoal(
    id: 'goal_${DateTime.now().millisecondsSinceEpoch}',
    name: result['name'] as String,
    targetAmount: (result['target'] as double).abs(),
    currentAmount: (result['current'] as double).abs(),
    deadline: result['deadline'] as DateTime,
    color: const Color(0xFFB7F44A).toARGB32(),
  );

  await vm.addSavingsGoal(goal);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Savings goal saved')),
    );
  }
}

Future<void> _confirmDeleteGoal(
  BuildContext context,
  TrackerViewModel vm,
  SavingsGoal goal,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Delete "${goal.name}"?'),
      content: const Text(
        'This removes the goal. Money you moved into it stays out of your wallets — withdraw it first if you want it back in a wallet.',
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
    await vm.deleteSavingsGoal(goal.id);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Goal deleted')),
      );
    }
  }
}

Future<void> _editGoalDialog(
  BuildContext context,
  TrackerViewModel vm,
  SavingsGoal goal,
) async {
  final nameCtrl = TextEditingController(text: goal.name);
  final targetCtrl = TextEditingController(text: MoneyInput.text(goal.targetAmount));
  DateTime deadline = goal.deadline;
  Color color = Color(goal.color);
  const palette = [
    0xFFB7F44A,
    0xFFB6BBFF,
    0xFFFF7268,
    0xFFF6E665,
    0xFF0B8457,
    0xFF3B82F6,
    0xFFEC4899,
  ];

  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: const Text('Edit goal'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Goal name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: targetCtrl,
                keyboardType: MoneyInput.keyboardType,
                inputFormatters: MoneyInput.formatters,
                decoration: const InputDecoration(labelText: 'Target amount'),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: deadline,
                    firstDate: DateTime.now().subtract(const Duration(days: 365)),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
                  );
                  if (picked != null) setDialogState(() => deadline = picked);
                },
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Deadline'),
                  child: Text(DateFormat('d MMM yyyy').format(deadline)),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Color',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: [
                  for (final c in palette)
                    GestureDetector(
                      onTap: () => setDialogState(() => color = Color(c)),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Color(c),
                          shape: BoxShape.circle,
                          border: color.toARGB32() == c
                              ? Border.all(
                                  color: AppColors.textPrimary,
                                  width: 2,
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              final v = double.tryParse(targetCtrl.text.replaceAll(',', ''));
              if (v == null || v <= 0) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );

  if (saved != true) return;
  final target = double.tryParse(targetCtrl.text.replaceAll(',', ''));
  if (target == null || target <= 0) return;
  goal.name = nameCtrl.text.trim();
  goal.targetAmount = target;
  goal.deadline = deadline;
  goal.color = color.toARGB32();
  await vm.updateSavingsGoal(goal);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Goal updated')),
    );
  }
}

class _SavingPlansRingPainter extends CustomPainter {
  final List<SavingsGoal> goals;
  final AnalyticsPalette palette;
  final List<Color> colors;
  final double sweepProgress;
  final String? highlightedGoalId;

  _SavingPlansRingPainter({
    required this.goals,
    required this.palette,
    required this.colors,
    required this.sweepProgress,
    required this.highlightedGoalId,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 20;
    const strokeWidth = 22.0;

    // Subtle track underneath
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = palette.cardElevated
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    if (goals.isEmpty) {
      // Decorative ring preview when user hasn't added any saving plan yet.
      final previewColors = [palette.lime, palette.lavender, palette.amber, palette.coral];
      const gap = 0.24;
      final span = (2 * math.pi / previewColors.length) - gap;
      var angle = -math.pi / 2;
      for (final color in previewColors) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          angle,
          span * sweepProgress,
          false,
          Paint()
            ..color = color.withValues(alpha: 0.32)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth
            ..strokeCap = StrokeCap.round,
        );
        angle += span + gap;
      }
      return;
    }

    // Weight each arc by saved amount (or target if nothing saved yet) so
    // every goal appears clearly in the segmented donut ring.
    final weights = [
      for (final g in goals)
        g.currentAmount > 0 ? g.currentAmount : math.max(1.0, g.targetAmount),
    ];
    final sum = weights.fold<double>(0, (s, w) => s + w);
    if (sum <= 0) return;

    final gap = goals.length > 1 ? 0.22 : 0.0;
    final availableCircle = math.max(0.2, (2 * math.pi) - gap * goals.length);
    final maxSweep = availableCircle * sweepProgress;
    var startAngle = -math.pi / 2 + gap / 2;
    var drawn = 0.0;

    for (var i = 0; i < goals.length; i++) {
      final rawSpan = (weights[i] / sum) * availableCircle;
      final remaining = maxSweep - drawn;
      if (remaining <= 0) break;
      final currentSpan = math.min(rawSpan, remaining);
      final color = goals[i].isPaused
          ? palette.textSecondary
          : colors[i % colors.length];
      final isHighlighted = highlightedGoalId == goals[i].id;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        currentSpan,
        false,
        Paint()
          ..color = color.withValues(
            alpha: highlightedGoalId != null && !isHighlighted ? 0.35 : 1.0,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = isHighlighted ? strokeWidth + 4 : strokeWidth
          ..strokeCap = StrokeCap.round,
      );

      startAngle += rawSpan + gap;
      drawn += rawSpan;
    }
  }

  @override
  bool shouldRepaint(covariant _SavingPlansRingPainter old) =>
      old.sweepProgress != sweepProgress ||
      old.goals.length != goals.length ||
      old.highlightedGoalId != highlightedGoalId ||
      old.palette.isDark != palette.isDark;
}

class _SavingPlanCard extends StatelessWidget {
  final SavingsGoal goal;
  final Color accentColor;
  final String symbol;
  final AnalyticsPalette palette;
  final int motionKey;
  final bool isHighlighted;
  final VoidCallback onTap;
  final VoidCallback onAddFunds;
  final VoidCallback onReduceFunds;
  final VoidCallback onEdit;
  final VoidCallback onTogglePaused;
  final VoidCallback onDelete;

  const _SavingPlanCard({
    required this.goal,
    required this.accentColor,
    required this.symbol,
    required this.palette,
    required this.motionKey,
    required this.isHighlighted,
    required this.onTap,
    required this.onAddFunds,
    required this.onReduceFunds,
    required this.onEdit,
    required this.onTogglePaused,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final progress = goal.targetAmount > 0
        ? (goal.currentAmount / goal.targetAmount).clamp(0.0, 1.0)
        : 0.0;
    final pct = (progress * 100).round();
    final daysLeft = goal.deadline.difference(DateTime.now()).inDays;
    final subtitle = goal.isPaused
        ? 'Paused'
        : goal.isCompleted
            ? 'Goal reached'
            : daysLeft >= 0
                ? '$daysLeft days left'
                : 'Past deadline';

    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isHighlighted ? accentColor.withValues(alpha: 0.7) : p.border,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 12, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: p.cardElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: Icon(
                      _iconForGoal(goal.icon),
                      color: accentColor,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          goal.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$subtitle · ${MoneyFormat.compact(goal.currentAmount, symbol: symbol)} saved',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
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
                        MoneyFormat.money(goal.targetAmount, symbol: symbol),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Due ${DateFormat('dd MMM').format(goal.deadline)}',
                        style: TextStyle(fontSize: 11, color: p.textSecondary),
                      ),
                    ],
                  ),
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    color: p.cardElevated,
                    icon: Icon(
                      Icons.more_vert,
                      size: 18,
                      color: p.textSecondary,
                    ),
                    onSelected: (v) {
                      switch (v) {
                        case 'add':
                          onAddFunds();
                          break;
                        case 'reduce':
                          onReduceFunds();
                          break;
                        case 'edit':
                          onEdit();
                          break;
                        case 'pause':
                          onTogglePaused();
                          break;
                        case 'delete':
                          onDelete();
                          break;
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'add',
                        child: Text(
                          'Add funds',
                          style: TextStyle(color: p.textPrimary),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'reduce',
                        child: Text(
                          'Reduce funds',
                          style: TextStyle(color: p.textPrimary),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(
                          'Edit goal',
                          style: TextStyle(color: p.textPrimary),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'pause',
                        child: Text(
                          goal.isPaused ? 'Resume goal' : 'Pause goal',
                          style: TextStyle(color: p.textPrimary),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Delete goal',
                          style: TextStyle(color: p.coral),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Animated rounded progress bar matching the screenshot
              TweenAnimationBuilder<double>(
                key: ValueKey('${goal.id}_$motionKey'),
                tween: Tween<double>(begin: 0, end: progress),
                duration: const Duration(milliseconds: 850),
                curve: Curves.easeOutCubic,
                builder: (context, val, _) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: val,
                      minHeight: 7,
                      backgroundColor: p.cardElevated,
                      valueColor: AlwaysStoppedAnimation<Color>(accentColor),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '$pct% progress',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: onAddFunds,
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        '+ Add funds',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.isDark ? accentColor : AppColors.primary,
                        ),
                      ),
                    ),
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

IconData _iconForGoal(String icon) {
  switch (icon) {
    case 'savings':
      return Icons.shield_outlined;
    case 'laptop':
      return Icons.laptop_outlined;
    case 'other_houses':
      return Icons.location_on_outlined;
    case 'flight':
      return Icons.flight_outlined;
    default:
      return Icons.flag_outlined;
  }
}
