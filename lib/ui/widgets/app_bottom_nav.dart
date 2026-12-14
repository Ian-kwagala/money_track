import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// One tab in [AppBottomNav].
class AppNavItem {
  final String label;
  final IconData icon;

  const AppNavItem({required this.label, required this.icon});
}

/// The central action button in [AppBottomNav].
class AppNavAction {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  /// Read by screen readers; defaults to [label].
  final String? semanticLabel;

  const AppNavAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.semanticLabel,
  });
}

/// Floating pill bottom navigation bar matching the reference layout using the
/// app's own theme colours:
/// - Rounded floating capsule resting above the gesture inset.
/// - Active tab highlighted inside an animated stadium pill (`c.primary`).
/// - Central Add button kept cleanly in the middle of the pill bar.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTabSelected,
    required this.action,
  }) : assert(items.length == 4, 'Two tabs either side of the action');

  /// Exactly four: the first two left of [action], the last two right of it.
  final List<AppNavItem> items;

  /// Index into [items] of the selected tab, or -1 for none.
  final int currentIndex;

  final ValueChanged<int> onTabSelected;
  final AppNavAction action;

  static const barHeight = 66.0;
  static const bottomMargin = 10.0;
  static const overhang = 0.0;

  /// Total height reserved at the bottom of the screen, gesture area included.
  static double heightOf(BuildContext context) =>
      barHeight + bottomMargin + MediaQuery.viewPaddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final colors = _NavColors.of(context);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    Widget tab(int i) => Expanded(
          child: _PillTab(
            item: items[i],
            selected: currentIndex == i,
            colors: colors,
            onTap: () {
              if (currentIndex != i) HapticFeedback.selectionClick();
              onTabSelected(i);
            },
          ),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, bottomMargin + bottomInset),
      child: Container(
        height: barHeight,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: colors.bar,
          borderRadius: BorderRadius.circular(36),
          border: Border.all(color: colors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: colors.isDark ? 0.32 : 0.10),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tab(0),
            tab(1),
            Expanded(
              child: _CenterAddButton(action: action, colors: colors),
            ),
            tab(2),
            tab(3),
          ],
        ),
      ),
    );
  }
}

/// One tab inside the floating pill bar. When selected, wraps icon + label in
/// a coloured stadium capsule just like the reference navbar.
class _PillTab extends StatelessWidget {
  final AppNavItem item;
  final bool selected;
  final _NavColors colors;
  final VoidCallback onTap;

  const _PillTab({
    required this.item,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? colors.activeFg : colors.unselected;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: selected ? colors.activePill : Colors.transparent,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(item.icon, size: 21, color: fg),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.1,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Center Add button inside the floating pill navbar. Uses a crisp circular
/// primary button paired with its label so it stands out while staying flush
/// inside the floating pill.
class _CenterAddButton extends StatefulWidget {
  final AppNavAction action;
  final _NavColors colors;

  const _CenterAddButton({required this.action, required this.colors});

  @override
  State<_CenterAddButton> createState() => _CenterAddButtonState();
}

class _CenterAddButtonState extends State<_CenterAddButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Semantics(
      button: true,
      label: widget.action.semanticLabel ?? widget.action.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          HapticFeedback.lightImpact();
          widget.action.onPressed();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.92 : 1.0,
          duration: const Duration(milliseconds: 120),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: c.addBg,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: c.addBg.withValues(alpha: 0.30),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(widget.action.icon, size: 20, color: c.addFg),
              ),
              const SizedBox(height: 2),
              Text(
                widget.action.label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: c.addLabel,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavColors {
  final bool isDark;
  final Color bar;
  final Color border;
  final Color activePill;
  final Color activeFg;
  final Color unselected;
  final Color addBg;
  final Color addFg;
  final Color addLabel;

  const _NavColors({
    required this.isDark,
    required this.bar,
    required this.border,
    required this.activePill,
    required this.activeFg,
    required this.unselected,
    required this.addBg,
    required this.addFg,
    required this.addLabel,
  });

  factory _NavColors.of(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _NavColors(
      isDark: dark,
      bar: dark ? AppColors.darkCard : Colors.white,
      border: dark ? AppColors.darkBorder : AppColors.border,
      activePill: dark ? AppColors.darkPrimary : AppColors.primary,
      activeFg: dark ? const Color(0xFF061610) : Colors.white,
      unselected: c.mutedForeground,
      addBg: dark ? AppColors.darkTextPrimary : AppColors.textPrimary,
      addFg: dark ? AppColors.darkCard : Colors.white,
      addLabel: dark ? AppColors.darkTextPrimary : AppColors.textPrimary,
    );
  }
}
