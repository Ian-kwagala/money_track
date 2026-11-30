import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:money_track/data/hive_boxes.dart';
import 'package:money_track/data/money_repository.dart';
import 'package:money_track/models/app_settings.dart';
import 'package:money_track/services/cloud/cloud_codec.dart';
import 'package:money_track/services/expense_reminder_service.dart';
import 'package:money_track/viewmodels/tracker_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-memory test double for [ReminderScheduleBridge] so we can assert
/// what the service schedules and cancels without touching Android APIs.
class _FakeReminderBridge implements ReminderScheduleBridge {
  bool permissionRequested = false;
  int scheduleCalls = 0;
  int cancelCalls = 0;
  List<ScheduledReminder> lastScheduled = [];

  @override
  Future<void> requestPermission() async {
    permissionRequested = true;
  }

  @override
  Future<void> scheduleAll(List<ScheduledReminder> reminders) async {
    scheduleCalls++;
    lastScheduled = List<ScheduledReminder>.from(reminders);
  }

  @override
  Future<void> cancelAll() async {
    cancelCalls++;
    lastScheduled = [];
  }
}

Future<({Directory dir, TrackerViewModel vm})> _bootVm() async {
  final dir = await Directory.systemTemp.createTemp('mt_exp_rem_test');
  final repo = MoneyRepository();
  await repo.init(hivePath: dir.path);
  return (dir: dir, vm: TrackerViewModel(repo));
}

Future<void> _closeVm(Directory dir) async {
  await Hive.close();
  if (dir.existsSync()) {
    dir.deleteSync(recursive: true);
  }
}

/// Returns true if [dt] falls inside one of the 4 defined peak windows.
bool _isInsidePeakWindow(DateTime dt) {
  final mins = dt.hour * 60 + dt.minute;
  final allWindows = [
    ...ExpenseReminderService.earlyPeakWindows,
    ...ExpenseReminderService.latePeakWindows,
  ];
  return allWindows.any(
    (w) => mins >= w.startTotalMinutes && mins <= w.endTotalMinutes,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ExpenseReminderService.buildSchedule', () {
    test('schedules 2 reminders per full day inside peak windows only', () {
      // 06:00 AM is before all peak windows, so all 7 days get 2 reminders each.
      final now = DateTime(2026, 11, 30, 6, 0);
      final reminders = ExpenseReminderService.buildSchedule(
        now: now,
        days: 7,
        random: Random(42),
      );

      expect(reminders, hasLength(14));

      final ids = <int>{};
      for (final r in reminders) {
        expect(r.triggerAt.isAfter(now), isTrue);
        expect(_isInsidePeakWindow(r.triggerAt), isTrue,
            reason: 'Expected ${r.triggerAt} to be inside a peak window');
        expect(r.title.isNotEmpty, isTrue);
        expect(r.body.isNotEmpty, isTrue);
        expect(ids.add(r.id), isTrue, reason: 'Reminder IDs must be unique');
      }
    });

    test('skips windows already passed today', () {
      // 22:00 is after all peak windows for today, so only the remaining 6 days
      // should be scheduled (6 * 2 = 12 reminders).
      final lateNight = DateTime(2026, 11, 30, 22, 0);
      final reminders = ExpenseReminderService.buildSchedule(
        now: lateNight,
        days: 7,
        random: Random(7),
      );

      expect(reminders, hasLength(12));
      for (final r in reminders) {
        expect(r.triggerAt.isAfter(lateNight), isTrue);
      }
    });
  });

  group('ExpenseReminderService lifecycle & settings toggle', () {
    test('schedules once per day, cancels when disabled, and reschedules when re-enabled',
        () async {
      final env = await _bootVm();
      try {
        final vm = env.vm;
        final bridge = _FakeReminderBridge();
        var currentNow = DateTime(2026, 11, 30, 7, 0);

        final service = ExpenseReminderService(
          vm: vm,
          bridge: bridge,
          clock: () => currentNow,
          random: Random(99),
        );

        await service.start();
        expect(bridge.permissionRequested, isTrue);
        expect(bridge.scheduleCalls, 1);
        expect(bridge.lastScheduled, hasLength(14));

        // Syncing again on the same day should not re-roll today's reminders.
        await service.syncSchedule();
        expect(bridge.scheduleCalls, 1);

        // Moving to the next day tops up the 7-day rolling schedule.
        currentNow = DateTime(2026, 12, 1, 7, 0);
        await service.syncSchedule();
        expect(bridge.scheduleCalls, 2);

        // Turning off daily expense reminders cancels all pending alarms.
        await vm.updateSettings(vm.settings..expenseRemindersEnabled = false);
        await service.syncSchedule();
        expect(bridge.cancelCalls, 1);
        expect(bridge.lastScheduled, isEmpty);

        // Turning it back on immediately schedules a fresh batch.
        await vm.updateSettings(vm.settings..expenseRemindersEnabled = true);
        await service.syncSchedule();
        expect(bridge.scheduleCalls, 3);
        expect(bridge.lastScheduled, hasLength(14));

        service.dispose();
      } finally {
        await _closeVm(env.dir);
      }
    });
  });

  group('CloudCodec expenseRemindersEnabled sync', () {
    test('encodes and decodes expenseRemindersEnabled with true default', () {
      final settings = AppSettings(expenseRemindersEnabled: false);
      final encoded = CloudCodec.encode(HiveBoxes.settings, settings);
      expect(encoded['expenseRemindersEnabled'], isFalse);

      final decoded = CloudCodec.decode(HiveBoxes.settings, encoded) as AppSettings;
      expect(decoded.expenseRemindersEnabled, isFalse);

      // Older cloud documents without the key should default to true.
      final legacyMap = Map<String, dynamic>.from(encoded)
        ..remove('expenseRemindersEnabled');
      final legacyDecoded =
          CloudCodec.decode(HiveBoxes.settings, legacyMap) as AppSettings;
      expect(legacyDecoded.expenseRemindersEnabled, isTrue);
    });
  });
}
