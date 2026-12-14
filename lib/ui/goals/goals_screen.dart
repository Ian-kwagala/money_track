import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../viewmodels/tracker_view_model.dart';
import '../reports/analytics_widgets.dart';
import '../reports/saving_plans_view.dart';

/// Dedicated Saving Plans screen (`/goals`) matching the Saving Plans view
/// in the reference design: multi-segment animated ring, real-time counting
/// Total Savings, interactive plan cards, and `+ New Saving Plans` CTA.
class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key});

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  int _motionKey = 1;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final p = AnalyticsPalette.of(context);
    final isDark = vm.settings.darkMode;

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: AnalyticsTopBar(
                title: 'Saving Plans',
                showBack: true,
                isDarkMode: isDark,
                onReplay: () => setState(() => _motionKey++),
                onToggleTheme: () =>
                    vm.updateSettings(vm.settings..darkMode = !isDark),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: SavingPlansView(
                  motionKey: _motionKey,
                  showBottomSpacer: false,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
