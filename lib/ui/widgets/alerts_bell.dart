import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/alerts_service.dart';
import '../../viewmodels/tracker_view_model.dart';
import '../theme/app_theme.dart';

/// Bell in the Home header with a badge counting the alerts not yet
/// dismissed. Opens the Alerts screen.
class AlertsBell extends StatelessWidget {
  final Color? backgroundColor;
  final Color? iconColor;
  final Color? badgeBorderColor;
  final Color? borderColor;

  const AlertsBell({
    super.key,
    this.backgroundColor,
    this.iconColor,
    this.badgeBorderColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TrackerViewModel>();
    final count = context.watch<AlertsService>().countFor(vm);
    final c = context.colors;

    // Screen readers hear one button with the count, instead of the icon and
    // badge as separate items.
    return Semantics(
      button: true,
      label: count == 0 ? 'Alerts' : 'Alerts, $count unread',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => Navigator.pushNamed(context, '/alerts'),
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          width: 38,
          height: 38,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: backgroundColor ?? c.muted,
                  shape: BoxShape.circle,
                  border: borderColor != null
                      ? Border.all(color: borderColor!, width: 1)
                      : null,
                ),
                child: Icon(
                  Icons.notifications_outlined,
                  color: iconColor ?? c.textPrimary,
                  size: 19,
                ),
              ),
              // Red count badge over the top-right corner. Its border uses the
              // header background so it looks cut out of the bell.
              if (count > 0)
                Positioned(
                  top: -3,
                  right: -3,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.danger,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: badgeBorderColor ?? Theme.of(context).scaffoldBackgroundColor,
                        width: 2,
                      ),
                    ),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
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
