import 'package:intl/intl.dart';

import '../models/category.dart';
import '../models/transaction.dart';
import '../models/wallet.dart';
import '../ui/format/money_format.dart';

/// How transactions are grouped in the Recent Transactions and Transactions
/// screens.
enum TransactionGroupBy {
  day,
  week,
  month,
}

extension TransactionGroupByLabel on TransactionGroupBy {
  /// Short label shown in the Day / Week / Month selector.
  String get label => switch (this) {
        TransactionGroupBy.day => 'Day',
        TransactionGroupBy.week => 'Week',
        TransactionGroupBy.month => 'Month',
      };
}

/// Filter criteria that can be combined to narrow down a list of transactions.
///
/// Any null / empty field means "no filter on this value".
class TransactionFilter {
  /// Free-text search across note, category name, wallet name, and amount.
  final String query;

  /// Optional transaction type filter (expense, income, or transfer).
  final TxType? type;

  /// Optional category ID filter.
  final String? categoryId;

  /// Optional wallet ID filter (matches either sending or receiving wallet).
  final String? walletId;

  /// Optional minimum transaction amount (inclusive).
  final double? minAmount;

  /// Optional maximum transaction amount (inclusive).
  final double? maxAmount;

  const TransactionFilter({
    this.query = '',
    this.type,
    this.categoryId,
    this.walletId,
    this.minAmount,
    this.maxAmount,
  });

  /// Number of structured value filters currently active (excluding the
  /// inline text search bar, which has its own clear button).
  int get activeValueFilterCount {
    var count = 0;
    if (type != null) count++;
    if (categoryId != null && categoryId!.isNotEmpty) count++;
    if (walletId != null && walletId!.isNotEmpty) count++;
    if (minAmount != null) count++;
    if (maxAmount != null) count++;
    return count;
  }

  /// True when any structured filter OR text search is active.
  bool get hasAnyFilter => activeValueFilterCount > 0 || query.trim().isNotEmpty;

  /// Returns a copy with updated fields. Use the `clear*` flags to reset
  /// nullable fields back to null.
  TransactionFilter copyWith({
    String? query,
    TxType? type,
    bool clearType = false,
    String? categoryId,
    bool clearCategory = false,
    String? walletId,
    bool clearWallet = false,
    double? minAmount,
    bool clearMinAmount = false,
    double? maxAmount,
    bool clearMaxAmount = false,
  }) {
    return TransactionFilter(
      query: query ?? this.query,
      type: clearType ? null : (type ?? this.type),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      walletId: clearWallet ? null : (walletId ?? this.walletId),
      minAmount: clearMinAmount ? null : (minAmount ?? this.minAmount),
      maxAmount: clearMaxAmount ? null : (maxAmount ?? this.maxAmount),
    );
  }

  /// Clears all value filters while optionally keeping the search query.
  TransactionFilter clearValueFilters() => TransactionFilter(query: query);
}

/// One grouped bucket of transactions (a single day, week, or month) with its
/// display label and totals.
class TransactionGroup {
  /// Start of the period (midnight on the day, Monday of the week, or 1st of
  /// the month). Used to sort groups newest-first.
  final DateTime bucketStart;

  /// Human-readable heading such as "TODAY", "THIS WEEK", or "DECEMBER 2026".
  final String label;

  /// Transactions inside this period, sorted newest-first.
  final List<TxRecord> items;

  /// Sum of expense transactions in this group.
  final double totalExpense;

  /// Sum of income transactions in this group.
  final double totalIncome;

  const TransactionGroup({
    required this.bucketStart,
    required this.label,
    required this.items,
    required this.totalExpense,
    required this.totalIncome,
  });
}

/// Pure helper that filters, sorts, and groups transactions by day, week,
/// or month.
///
/// Whenever a transaction is edited (for example, its date, amount, wallet,
/// or category changes), running [applyFilter] + [groupTransactions] places
/// it straight into its new chronological position and matching period group.
class TransactionOrganizer {
  /// Filters [transactions] using [filter] and returns them sorted newest-first.
  static List<TxRecord> applyFilter({
    required List<TxRecord> transactions,
    required TransactionFilter filter,
    required Category? Function(String id) categoryById,
    required Wallet Function(String id) walletById,
  }) {
    // Drop commas so typing "25,000" matches an amount of 25000.
    final q = filter.query.trim().toLowerCase().replaceAll(',', '');

    final result = transactions.where((tx) {
      if (filter.type != null && tx.type != filter.type) return false;
      if (filter.categoryId != null &&
          filter.categoryId!.isNotEmpty &&
          tx.categoryId != filter.categoryId) {
        return false;
      }
      if (filter.walletId != null && filter.walletId!.isNotEmpty) {
        final matchesWallet =
            tx.walletId == filter.walletId || tx.toWalletId == filter.walletId;
        if (!matchesWallet) return false;
      }
      if (filter.minAmount != null && tx.amount < filter.minAmount!) {
        return false;
      }
      if (filter.maxAmount != null && tx.amount > filter.maxAmount!) {
        return false;
      }

      if (q.isEmpty) return true;

      final cat = categoryById(tx.categoryId);
      final fromWallet = walletById(tx.walletId);
      final toWallet =
          tx.toWalletId != null ? walletById(tx.toWalletId!) : null;

      // Match note, category name, amount, or transfer display title.
      if (tx.note.toLowerCase().contains(q)) return true;
      if (cat != null && cat.name.toLowerCase().contains(q)) return true;
      if (tx.amount.toStringAsFixed(0).contains(q)) return true;

      if (tx.type == TxType.transfer) {
        final transferTitle = toWallet != null
            ? '${fromWallet.name} → ${toWallet.name}'.toLowerCase()
            : fromWallet.name.toLowerCase();
        if (transferTitle.contains(q)) return true;
      } else {
        final fallbackTitle = tx.type == TxType.income ? 'income' : 'expense';
        if (fallbackTitle.contains(q)) return true;
      }

      return false;
    }).toList();

    // Always sort newest-first so edited dates immediately reposition items.
    result.sort((a, b) => b.dateTime.compareTo(a.dateTime));
    return result;
  }

  /// Groups [transactions] into [TransactionGroup] buckets based on [groupBy].
  ///
  /// Both the groups and the transactions inside each group are ordered
  /// newest-first.
  static List<TransactionGroup> groupTransactions({
    required List<TxRecord> transactions,
    required TransactionGroupBy groupBy,
    DateTime? now,
  }) {
    final referenceNow = now ?? DateTime.now();
    final sorted = [...transactions]
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));

    final buckets = <DateTime, List<TxRecord>>{};
    for (final tx in sorted) {
      final key = bucketStartFor(tx.dateTime, groupBy);
      buckets.putIfAbsent(key, () => []).add(tx);
    }

    final keys = buckets.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final start in keys)
        _buildGroup(
          bucketStart: start,
          items: buckets[start]!,
          groupBy: groupBy,
          now: referenceNow,
        ),
    ];
  }

  /// Returns the normalized start date for the day, week (Monday), or month
  /// containing [date].
  static DateTime bucketStartFor(DateTime date, TransactionGroupBy groupBy) {
    switch (groupBy) {
      case TransactionGroupBy.day:
        return DateTime(date.year, date.month, date.day);
      case TransactionGroupBy.week:
        // ISO-style week starting on Monday (weekday == 1).
        final daysFromMonday = date.weekday - DateTime.monday;
        return DateTime(date.year, date.month, date.day)
            .subtract(Duration(days: daysFromMonday));
      case TransactionGroupBy.month:
        return DateTime(date.year, date.month, 1);
    }
  }

  /// Formats a friendly uppercase label for a day, week, or month bucket.
  static String bucketLabel(
    DateTime bucketStart,
    TransactionGroupBy groupBy,
    DateTime now,
  ) {
    switch (groupBy) {
      case TransactionGroupBy.day:
        if (MoneyFormat.isSameDay(bucketStart, now)) return 'TODAY';
        if (MoneyFormat.isSameDay(
            bucketStart, now.subtract(const Duration(days: 1)))) {
          return 'YESTERDAY';
        }
        return DateFormat('EEEE, d MMM yyyy').format(bucketStart).toUpperCase();

      case TransactionGroupBy.week:
        final thisWeekStart = bucketStartFor(now, TransactionGroupBy.week);
        final lastWeekStart = thisWeekStart.subtract(const Duration(days: 7));
        if (MoneyFormat.isSameDay(bucketStart, thisWeekStart)) {
          return 'THIS WEEK';
        }
        if (MoneyFormat.isSameDay(bucketStart, lastWeekStart)) {
          return 'LAST WEEK';
        }
        final weekEnd = bucketStart.add(const Duration(days: 6));
        final sameMonth = bucketStart.month == weekEnd.month &&
            bucketStart.year == weekEnd.year;
        if (sameMonth) {
          final monthYear = DateFormat('MMM yyyy').format(weekEnd);
          return '${bucketStart.day} – ${weekEnd.day} $monthYear'.toUpperCase();
        }
        final startStr = DateFormat('d MMM').format(bucketStart);
        final endStr = DateFormat('d MMM yyyy').format(weekEnd);
        return '$startStr – $endStr'.toUpperCase();

      case TransactionGroupBy.month:
        if (bucketStart.year == now.year && bucketStart.month == now.month) {
          return 'THIS MONTH';
        }
        return DateFormat('MMMM yyyy').format(bucketStart).toUpperCase();
    }
  }

  static TransactionGroup _buildGroup({
    required DateTime bucketStart,
    required List<TxRecord> items,
    required TransactionGroupBy groupBy,
    required DateTime now,
  }) {
    var expense = 0.0;
    var income = 0.0;
    for (final tx in items) {
      if (tx.type == TxType.expense) expense += tx.amount;
      if (tx.type == TxType.income) income += tx.amount;
    }
    return TransactionGroup(
      bucketStart: bucketStart,
      label: bucketLabel(bucketStart, groupBy, now),
      items: items,
      totalExpense: expense,
      totalIncome: income,
    );
  }
}
