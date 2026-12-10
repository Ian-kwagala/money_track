import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:money_track/data/money_repository.dart';
import 'package:money_track/models/transaction.dart';
import 'package:money_track/services/alerts_service.dart';
import 'package:money_track/services/capture/capture_service.dart';
import 'package:money_track/services/cloud/announcement_service.dart';
import 'package:money_track/services/transaction_organizer.dart';
import 'package:money_track/ui/dashboard/dashboard_screen.dart';
import 'package:money_track/ui/widgets/transaction_tile.dart';
import 'package:money_track/viewmodels/tracker_view_model.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'capture/capture_test_helpers.dart' show FakeSmsBridge;
import 'widgets/real_fonts.dart';
import 'widgets/test_theme.dart';

Future<({Directory dir, TrackerViewModel vm})> _bootVm() async {
  final dir = await Directory.systemTemp.createTemp('mt_org_test');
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

void main() {
  setUpAll(loadRealFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('TransactionOrganizer grouping and filtering', () {
    test('groups transactions by Day, Week, and Month and repositions edited dates',
        () async {
      final env = await _bootVm();
      try {
        final vm = env.vm;
        final walletId = vm.wallets.first.id;
        final catId = vm.expenseCategories.first.id;
        // Sunday, 6 Dec 2026
        final now = DateTime(2026, 12, 6, 15, 0);

        final txToday = TxRecord(
          id: 'tx_today',
          type: TxType.expense,
          amount: 10000,
          walletId: walletId,
          categoryId: catId,
          note: 'Lunch',
          dateTime: DateTime(2026, 12, 6, 12, 0),
        );
        final txEarlierThisWeek = TxRecord(
          id: 'tx_week',
          type: TxType.expense,
          amount: 20000,
          walletId: walletId,
          categoryId: catId,
          note: 'Transport',
          dateTime: DateTime(2026, 12, 2, 9, 0), // Wednesday same week
        );
        final txLastMonth = TxRecord(
          id: 'tx_last_month',
          type: TxType.income,
          amount: 500000,
          walletId: walletId,
          categoryId: vm.incomeCategories.first.id,
          note: 'Salary',
          dateTime: DateTime(2026, 11, 20, 10, 0),
        );

        await vm.addTransaction(txToday);
        await vm.addTransaction(txEarlierThisWeek);
        await vm.addTransaction(txLastMonth);

        // Day grouping -> 3 distinct days.
        final byDay = TransactionOrganizer.groupTransactions(
          transactions: vm.transactions,
          groupBy: TransactionGroupBy.day,
          now: now,
        );
        expect(byDay, hasLength(3));
        expect(byDay.first.label, 'TODAY');

        // Week grouping -> txToday & txEarlierThisWeek share "THIS WEEK".
        final byWeek = TransactionOrganizer.groupTransactions(
          transactions: vm.transactions,
          groupBy: TransactionGroupBy.week,
          now: now,
        );
        expect(byWeek, hasLength(2));
        expect(byWeek.first.label, 'THIS WEEK');
        expect(byWeek.first.items, hasLength(2));
        expect(byWeek.first.totalExpense, 30000);

        // Month grouping -> December ("THIS MONTH") and November.
        final byMonth = TransactionOrganizer.groupTransactions(
          transactions: vm.transactions,
          groupBy: TransactionGroupBy.month,
          now: now,
        );
        expect(byMonth, hasLength(2));
        expect(byMonth.first.label, 'THIS MONTH');
        expect(byMonth.last.label, 'NOVEMBER 2026');

        // Edit txToday's date back to November and change its amount -> it
        // should automatically move into the November group and update balance.
        final balanceBefore = vm.walletById(walletId).currentBalance;
        await vm.updateTransaction(TxRecord(
          id: txToday.id,
          type: TxType.expense,
          amount: 25000, // +15,000 more spent
          walletId: walletId,
          categoryId: catId,
          note: 'Lunch edited',
          dateTime: DateTime(2026, 11, 25, 13, 0),
        ));

        expect(vm.walletById(walletId).currentBalance, balanceBefore - 15000);
        final byMonthAfterEdit = TransactionOrganizer.groupTransactions(
          transactions: vm.transactions,
          groupBy: TransactionGroupBy.month,
          now: now,
        );
        expect(byMonthAfterEdit.first.items, hasLength(1)); // Only txEarlierThisWeek in Dec
        expect(byMonthAfterEdit.last.items, hasLength(2)); // txToday moved to Nov
        expect(byMonthAfterEdit.last.items.first.id, 'tx_today'); // Nov 25 > Nov 20
      } finally {
        await _closeVm(env.dir);
      }
    });

    test('filters by type, category, wallet, and min/max amount', () async {
      final env = await _bootVm();
      try {
        final vm = env.vm;
        final w1 = vm.wallets[0];
        final w2 = vm.wallets.length > 1 ? vm.wallets[1] : vm.wallets[0];
        final food = vm.expenseCategories[0];
        final transport = vm.expenseCategories[1];
        final salary = vm.incomeCategories[0];
        final now = DateTime(2026, 12, 6, 10, 0);

        await vm.addTransaction(TxRecord(
          id: 't1',
          type: TxType.expense,
          amount: 15000,
          walletId: w1.id,
          categoryId: food.id,
          note: 'Coffee',
          dateTime: now,
        ));
        await vm.addTransaction(TxRecord(
          id: 't2',
          type: TxType.expense,
          amount: 80000,
          walletId: w2.id,
          categoryId: transport.id,
          note: 'Fuel',
          dateTime: now.subtract(const Duration(hours: 1)),
        ));
        await vm.addTransaction(TxRecord(
          id: 't3',
          type: TxType.income,
          amount: 250000,
          walletId: w1.id,
          categoryId: salary.id,
          note: 'Bonus',
          dateTime: now.subtract(const Duration(hours: 2)),
        ));

        // Filter by type = income
        final incomeOnly = TransactionOrganizer.applyFilter(
          transactions: vm.transactions,
          filter: const TransactionFilter(type: TxType.income),
          categoryById: vm.categoryById,
          walletById: vm.walletById,
        );
        expect(incomeOnly.map((t) => t.id), ['t3']);

        // Filter by category = food
        final foodOnly = TransactionOrganizer.applyFilter(
          transactions: vm.transactions,
          filter: TransactionFilter(categoryId: food.id),
          categoryById: vm.categoryById,
          walletById: vm.walletById,
        );
        expect(foodOnly.map((t) => t.id), ['t1']);

        // Filter by amount range 20,000..100,000
        final midRange = TransactionOrganizer.applyFilter(
          transactions: vm.transactions,
          filter: const TransactionFilter(minAmount: 20000, maxAmount: 100000),
          categoryById: vm.categoryById,
          walletById: vm.walletById,
        );
        expect(midRange.map((t) => t.id), ['t2']);

        // Filter by wallet w1 + minAmount 100,000
        final combo = TransactionOrganizer.applyFilter(
          transactions: vm.transactions,
          filter: TransactionFilter(walletId: w1.id, minAmount: 100000),
          categoryById: vm.categoryById,
          walletById: vm.walletById,
        );
        expect(combo.map((t) => t.id), ['t3']);
      } finally {
        await _closeVm(env.dir);
      }
    });
  });

  group('Dashboard recent section grouping, filtering, and quick delete', () {
    testWidgets('switches Day/Week/Month grouping, filters values, and deletes from tile menu',
        (tester) async {
      late Directory dir;
      late TrackerViewModel vm;
      late CaptureService capture;

      await tester.runAsync(() async {
        final env = await _bootVm();
        dir = env.dir;
        vm = env.vm;
        capture = CaptureService(vm: vm, bridge: FakeSmsBridge());
        await capture.start(watchLifecycle: false);

        final walletId = vm.wallets.first.id;
        final now = DateTime.now();
        await vm.addTransaction(TxRecord(
          id: 'tx_dash_1',
          type: TxType.expense,
          amount: 12000,
          walletId: walletId,
          categoryId: vm.expenseCategories.first.id,
          note: 'Breakfast',
          dateTime: now,
        ));
        await vm.addTransaction(TxRecord(
          id: 'tx_dash_2',
          type: TxType.income,
          amount: 100000,
          walletId: walletId,
          categoryId: vm.incomeCategories.first.id,
          note: 'Freelance pay',
          dateTime: now.subtract(const Duration(minutes: 5)),
        ));
      });
      tester.view
        ..physicalSize = const Size(420, 900)
        ..devicePixelRatio = 1;

      try {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<TrackerViewModel>.value(value: vm),
              ChangeNotifierProvider<CaptureService>.value(value: capture),
              ChangeNotifierProvider(create: (_) => AnnouncementService()),
              ChangeNotifierProvider(create: (_) => AlertsService()),
            ],
            child: MaterialApp(
              theme: testAppTheme(),
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollable = find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first;

        await tester.scrollUntilVisible(
          find.byKey(const Key('dashboard_group_week')),
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        // Default Day grouping shows TODAY.
        expect(find.text('TODAY'), findsOneWidget);

        // Switch to Week grouping -> THIS WEEK.
        await tester.tap(find.byKey(const Key('dashboard_group_week')));
        await tester.pumpAndSettle();
        expect(find.text('THIS WEEK'), findsOneWidget);

        // Switch to Month grouping -> THIS MONTH.
        await tester.tap(find.byKey(const Key('dashboard_group_month')));
        await tester.pumpAndSettle();
        expect(find.text('THIS MONTH'), findsOneWidget);

        // Open filter sheet and filter by Income only.
        await tester.tap(find.byKey(const Key('dashboard_filter_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('filter_type_income')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('filter_apply_button')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: find.byType(TransactionTile), matching: find.text('Freelance pay')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: find.byType(TransactionTile), matching: find.text('Breakfast')),
          findsNothing,
        );

        // Quick 3-dot action menu is present on TransactionTile and opens Edit/Delete options.
        await tester.ensureVisible(find.byKey(const Key('tx_menu_tx_dash_2')));
        await tester.tap(find.byKey(const Key('tx_menu_tx_dash_2')));
        await tester.pumpAndSettle();
        expect(find.text('Edit'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);

        // Open Delete confirmation dialog and verify it appears cleanly.
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(find.text('Delete transaction?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Deleting via ViewModel removes the record and updates the wallet balance.
        final balanceBeforeDelete = vm.walletById(vm.wallets.first.id).currentBalance;
        await tester.runAsync(() => vm.deleteTransaction('tx_dash_2'));
        await tester.pumpAndSettle();
        expect(vm.transactions.any((t) => t.id == 'tx_dash_2'), isFalse);
        expect(
          vm.walletById(vm.wallets.first.id).currentBalance,
          balanceBeforeDelete - 100000,
        );

        // Unmount the widget tree before closing Hive.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        tester.view.reset();
        capture.dispose();
        await tester.runAsync(() => _closeVm(dir));
      }
    });
  });
}
