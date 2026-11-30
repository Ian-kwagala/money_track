import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../viewmodels/tracker_view_model.dart';

/// A single scheduled local push notification reminding the user to log
/// their expenses.
class ScheduledReminder {
  final int id;
  final DateTime triggerAt;
  final String title;
  final String body;
  final String windowName;

  const ScheduledReminder({
    required this.id,
    required this.triggerAt,
    required this.title,
    required this.body,
    required this.windowName,
  });

  /// Converts this reminder to a plain map sent over the MethodChannel to
  /// native Android code.
  Map<String, Object> toMap() => {
        'id': id,
        'triggerAtMillis': triggerAt.millisecondsSinceEpoch,
        'title': title,
        'body': body,
      };
}

/// Defines a peak spending time window in the day (using 24-hour local time)
/// along with friendly notification messages suited to that time of day.
class PeakWindow {
  final String name;
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
  final List<({String title, String body})> messages;

  const PeakWindow({
    required this.name,
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
    required this.messages,
  });

  /// Total minutes from midnight for the start of this window.
  int get startTotalMinutes => startHour * 60 + startMinute;

  /// Total minutes from midnight for the end of this window.
  int get endTotalMinutes => endHour * 60 + endMinute;
}

/// Platform abstraction for scheduling and cancelling expense reminders so
/// the service can be unit-tested without native Android channels.
abstract class ReminderScheduleBridge {
  /// Requests notification permission if the platform requires it.
  Future<void> requestPermission();

  /// Replaces all pending reminders on the device with [reminders].
  Future<void> scheduleAll(List<ScheduledReminder> reminders);

  /// Cancels every pending expense reminder on the device.
  Future<void> cancelAll();
}

/// Default bridge: sends schedule/cancel calls to `money_track/notifications`
/// on Android and acts as a safe no-op on other platforms.
class PlatformReminderScheduleBridge implements ReminderScheduleBridge {
  static const _channel = MethodChannel('money_track/notifications');

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> requestPermission() async {
    if (!_isAndroid) return;
    try {
      final status = await Permission.notification.status;
      if (status.isDenied) {
        await Permission.notification.request();
      }
    } catch (_) {
      // Never block app startup if permission checks aren't available.
    }
  }

  @override
  Future<void> scheduleAll(List<ScheduledReminder> reminders) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('scheduleExpenseReminders', {
        'reminders': reminders.map((r) => r.toMap()).toList(),
      });
    } catch (e) {
      debugPrint('Scheduling expense reminders failed: $e');
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('cancelExpenseReminders');
    } catch (e) {
      debugPrint('Cancelling expense reminders failed: $e');
    }
  }
}

/// Schedules random push notifications during peak spending hours to remind
/// the user to record their expenses and boost daily engagement.
///
/// How it works:
/// - Defines 4 peak spending windows: morning (08:30–10:30), lunch
///   (12:30–14:30), evening commute (17:30–19:30), and night wrap-up
///   (20:30–21:45).
/// - For each of the next [daysAhead] days (7 by default), picks 2 random
///   times: one during the earlier half of the day (morning or lunch) and
///   one during the later half (evening or night). This keeps reminders
///   well-spaced and never spammy.
/// - Watches [TrackerViewModel] so toggling reminders off in Settings
///   immediately cancels all pending alarms, and turning them back on
///   schedules a fresh 7-day set.
class ExpenseReminderService {
  /// Starting notification ID for expense reminders (separate from budget
  /// alert IDs 4300–4301).
  static const int baseNotificationId = 4400;

  /// Number of days to schedule ahead so reminders keep firing even if the
  /// user does not open the app for several days.
  static const int daysAhead = 7;

  /// Minimum lead time from "now" so a reminder never fires seconds after
  /// the user opens the app.
  static const Duration minLeadTime = Duration(minutes: 10);

  static const String _prefLastScheduledDay = 'expense_reminders_last_scheduled_day';

  /// Earlier-day peak windows (commute/breakfast and lunch/errands).
  static const List<PeakWindow> earlyPeakWindows = [
    PeakWindow(
      name: 'morning',
      startHour: 8,
      startMinute: 30,
      endHour: 10,
      endMinute: 30,
      messages: [
        (
          title: 'Good morning! Quick money check',
          body: 'Paid for transport, coffee, or breakfast? Log it now while it is fresh.',
        ),
        (
          title: 'Start your day on budget',
          body: 'Any morning spending so far? Tap to record it in seconds.',
        ),
        (
          title: 'Morning expense reminder',
          body: 'Keep your daily balance accurate — add any quick purchases from this morning.',
        ),
      ],
    ),
    PeakWindow(
      name: 'lunch',
      startHour: 12,
      startMinute: 30,
      endHour: 14,
      endMinute: 30,
      messages: [
        (
          title: 'Lunchtime expense check',
          body: 'Grabbed lunch or ran a midday errand? Record it before it slips away.',
        ),
        (
          title: 'Midday spending reminder',
          body: 'Take 10 seconds to log your midday expenses and stay on top of your budget.',
        ),
        (
          title: 'Quick midday check-in',
          body: 'Spent cash or mobile money around lunch? Tap to add it to MoneyTrack.',
        ),
      ],
    ),
  ];

  /// Later-day peak windows (evening commute/dinner and night wrap-up).
  static const List<PeakWindow> latePeakWindows = [
    PeakWindow(
      name: 'evening',
      startHour: 17,
      startMinute: 30,
      endHour: 19,
      endMinute: 30,
      messages: [
        (
          title: 'Heading home? Log today\'s spend',
          body: 'Bought groceries, fuel, or a ride home? Record it now to keep your total accurate.',
        ),
        (
          title: 'Evening expense check-in',
          body: 'Busy afternoon? Tap to quickly add any expenses you made today.',
        ),
        (
          title: 'Don\'t lose track of today\'s spending',
          body: 'A quick 10-second log right now saves you from guessing later.',
        ),
      ],
    ),
    PeakWindow(
      name: 'night',
      startHour: 20,
      startMinute: 30,
      endHour: 21,
      endMinute: 45,
      messages: [
        (
          title: 'Wrap up today\'s spending',
          body: 'Did you spend any cash or mobile money today? Log it before you call it a night.',
        ),
        (
          title: 'End-of-day money check',
          body: 'Close out your day right — record any unlogged expenses in MoneyTrack.',
        ),
        (
          title: 'Before you rest for the night',
          body: 'Keep your streak going! Take a quick moment to record today\'s expenses.',
        ),
      ],
    ),
  ];

  final TrackerViewModel vm;
  final ReminderScheduleBridge bridge;
  final DateTime Function() _now;
  final Random _random;

  bool _started = false;
  bool? _lastKnownEnabled;
  Future<void>? _inFlight;
  bool _pending = false;

  ExpenseReminderService({
    required this.vm,
    ReminderScheduleBridge? bridge,
    DateTime Function()? clock,
    Random? random,
  })  : bridge = bridge ?? PlatformReminderScheduleBridge(),
        _now = clock ?? DateTime.now,
        _random = random ?? Random();

  /// Starts watching [vm] and schedules upcoming peak-hour reminders if enabled.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await bridge.requestPermission();
    vm.addListener(_onModelChanged);
    await syncSchedule();
  }

  void _onModelChanged() {
    syncSchedule();
  }

  /// Checks the user's current settings and either schedules or cancels
  /// upcoming reminders. Concurrent calls coalesce cleanly.
  Future<void> syncSchedule({bool force = false}) {
    if (_inFlight != null) {
      _pending = true;
      return _inFlight!;
    }
    _inFlight = _runLoop(force: force);
    return _inFlight!;
  }

  Future<void> _runLoop({required bool force}) async {
    try {
      var shouldForce = force;
      do {
        _pending = false;
        await _applySchedule(force: shouldForce);
        shouldForce = false;
      } while (_pending);
    } finally {
      _inFlight = null;
    }
  }

  Future<void> _applySchedule({required bool force}) async {
    final s = vm.settings;
    final enabled = s.notificationsEnabled && s.expenseRemindersEnabled;
    final prefs = await SharedPreferences.getInstance();

    if (!enabled) {
      // Only cancel if it was previously enabled, never synced, or forced.
      if (_lastKnownEnabled != false || force) {
        await bridge.cancelAll();
        await prefs.remove(_prefLastScheduledDay);
      }
      _lastKnownEnabled = false;
      return;
    }

    final now = _now();
    final todayKey = _dayKey(now);
    final lastScheduledDay = prefs.getString(_prefLastScheduledDay);
    final justTurnedOn = _lastKnownEnabled == false;

    _lastKnownEnabled = true;

    // Avoid re-rolling today's reminders every time the user reopens the app
    // on the same day, unless they just turned the setting back on.
    if (!force && !justTurnedOn && lastScheduledDay == todayKey) {
      return;
    }

    final reminders = buildSchedule(now: now, days: daysAhead, random: _random);
    await bridge.scheduleAll(reminders);
    await prefs.setString(_prefLastScheduledDay, todayKey);
  }

  /// Generates a list of random peak-hour reminders for the next [days] days.
  ///
  /// Each day gets up to 2 reminders:
  /// 1. One random minute inside either the morning or lunch window.
  /// 2. One random minute inside either the evening or night window.
  ///
  /// Any reminder earlier than `now + minLeadTime` is skipped.
  static List<ScheduledReminder> buildSchedule({
    required DateTime now,
    int days = daysAhead,
    Random? random,
  }) {
    final rng = random ?? Random();
    final earliestAllowed = now.add(minLeadTime);
    final results = <ScheduledReminder>[];
    var nextId = baseNotificationId;

    for (var dayOffset = 0; dayOffset < days; dayOffset++) {
      final date = DateTime(now.year, now.month, now.day).add(Duration(days: dayOffset));

      // Pick one earlier peak window (morning or lunch) and one later peak
      // window (evening or night) so reminders stay well spaced out.
      final chosenWindows = [
        earlyPeakWindows[rng.nextInt(earlyPeakWindows.length)],
        latePeakWindows[rng.nextInt(latePeakWindows.length)],
      ];

      for (final window in chosenWindows) {
        final spanMinutes = window.endTotalMinutes - window.startTotalMinutes;
        final offsetMinutes = spanMinutes > 0 ? rng.nextInt(spanMinutes + 1) : 0;
        final totalMinutes = window.startTotalMinutes + offsetMinutes;
        final triggerAt = DateTime(
          date.year,
          date.month,
          date.day,
          totalMinutes ~/ 60,
          totalMinutes % 60,
        );

        // Skip windows that have already passed (or are about to pass) today.
        if (triggerAt.isBefore(earliestAllowed)) continue;

        final copy = window.messages[rng.nextInt(window.messages.length)];
        results.add(ScheduledReminder(
          id: nextId++,
          triggerAt: triggerAt,
          title: copy.title,
          body: copy.body,
          windowName: window.name,
        ));
      }
    }

    return results;
  }

  static String _dayKey(DateTime dt) => '${dt.year}-${dt.month}-${dt.day}';

  void dispose() {
    if (_started) {
      vm.removeListener(_onModelChanged);
      _started = false;
    }
  }
}
