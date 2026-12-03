import 'package:decimal/decimal.dart';

import '../../../core/utils/date_json.dart';
import '../../../core/utils/decimal_json.dart';
import 'profit_records.dart';
import 'profit_summary.dart';

enum WeeklyChangeStatus { ok, insufficientData }

/// The week(s) without any record when the change cannot be explained.
enum MissingWeek { previous, current, both }

/// What one line of the explanation is about.
enum ChangeKind {
  hours,
  revenuePerHour,

  /// Revenue as one line: a week has revenue but no hours, so it cannot be
  /// split into hours and revenue per hour.
  revenue,
  expense,
}

/// One reason for the change in net profit, as money.
class ChangeComponent {
  const ChangeComponent({
    required this.kind,
    required this.effect,
    this.category,
    this.previous,
    this.current,
  });

  factory ChangeComponent.fromJson(Map<String, dynamic> json) =>
      ChangeComponent(
        kind: switch (json['kind']) {
          'revenue_per_hour' => ChangeKind.revenuePerHour,
          final String name => ChangeKind.values.byName(name),
          _ => throw FormatException('kind: ${json['kind']}'),
        },
        category: switch (json['category']) {
          final String name => ExpenseCategory.values.byName(name),
          _ => null,
        },
        previous: const NullableDecimalConverter().fromJson(json['previous']),
        current: const NullableDecimalConverter().fromJson(json['current']),
        effect: const DecimalConverter().fromJson(json['effect'] as Object),
      );

  final ChangeKind kind;

  /// Set for [ChangeKind.expense] only.
  final ExpenseCategory? category;

  /// Hours for [ChangeKind.hours], money otherwise. `null`: that week has no
  /// revenue per hour.
  final Decimal? previous;
  final Decimal? current;

  /// On net profit. All effects add up to [WeeklyChange.netProfitChange].
  final Decimal effect;
}

/// A work session with no linked income and no unlinked income on its start
/// date. Times are local.
class SessionWithoutIncome {
  const SessionWithoutIncome({
    required this.id,
    required this.startedAt,
    required this.endedAt,
  });

  factory SessionWithoutIncome.fromJson(Map<String, dynamic> json) =>
      SessionWithoutIncome(
        id: json['id'] as String,
        startedAt: DateTime.parse(json['started_at'] as String).toLocal(),
        endedAt: DateTime.parse(json['ended_at'] as String).toLocal(),
      );

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
}

class WeekFigures {
  const WeekFigures({
    required this.startDate,
    required this.endDate,
    required this.metrics,
  });

  factory WeekFigures.fromJson(Map<String, dynamic> json) => WeekFigures(
    startDate: parseIsoDate(json['start_date'] as String),
    endDate: parseIsoDate(json['end_date'] as String),
    metrics: ProfitMetrics.fromJson(json),
  );

  final DateTime startDate;

  /// Inclusive.
  final DateTime endDate;
  final ProfitMetrics metrics;
}

/// `GET /profit/weekly-change`: why net profit changed against the week
/// before, plus the records that make the figures wrong.
class WeeklyChange {
  const WeeklyChange({
    required this.status,
    required this.partialWeek,
    required this.current,
    required this.previous,
    required this.netProfitChange,
    required this.currency,
    this.missing,
    this.noWorkingHours = false,
    this.components = const [],
    this.sessionsWithoutIncomeCount = 0,
    this.sessionsWithoutIncome = const [],
    this.incomeWithoutHoursCount = 0,
    this.incomeWithoutHoursDates = const [],
  });

  factory WeeklyChange.fromJson(Map<String, dynamic> json) => WeeklyChange(
    status: switch (json['status']) {
      'ok' => WeeklyChangeStatus.ok,
      'insufficient_data' => WeeklyChangeStatus.insufficientData,
      final other => throw FormatException('status: $other'),
    },
    missing: switch (json['missing']) {
      final String name => MissingWeek.values.byName(name),
      _ => null,
    },
    noWorkingHours: json['reason'] == 'no_working_hours',
    partialWeek: json['partial_week'] as bool,
    current: WeekFigures.fromJson(json['current'] as Map<String, dynamic>),
    previous: WeekFigures.fromJson(json['previous'] as Map<String, dynamic>),
    netProfitChange: const DecimalConverter().fromJson(
      json['net_profit_change'] as Object,
    ),
    components: [
      for (final c in json['components'] as List<dynamic>)
        ChangeComponent.fromJson(c as Map<String, dynamic>),
    ],
    sessionsWithoutIncomeCount: json['sessions_without_income_count'] as int,
    sessionsWithoutIncome: [
      for (final s in json['sessions_without_income'] as List<dynamic>)
        SessionWithoutIncome.fromJson(s as Map<String, dynamic>),
    ],
    incomeWithoutHoursCount: json['income_without_hours_count'] as int,
    incomeWithoutHoursDates: [
      for (final d in json['income_without_hours_dates'] as List<dynamic>)
        parseIsoDate(d as String),
    ],
    currency: json['currency'] as String,
  );

  final WeeklyChangeStatus status;
  final MissingWeek? missing;

  /// A week has revenue but no working hours: revenue is one line.
  final bool noWorkingHours;

  /// The current week is still running: both weeks end on today's weekday.
  final bool partialWeek;
  final WeekFigures current;
  final WeekFigures previous;
  final Decimal netProfitChange;

  /// Largest effect first; zero effects are left out.
  final List<ChangeComponent> components;
  final int sessionsWithoutIncomeCount;

  /// Newest first, at most 20 of [sessionsWithoutIncomeCount].
  final List<SessionWithoutIncome> sessionsWithoutIncome;
  final int incomeWithoutHoursCount;
  final List<DateTime> incomeWithoutHoursDates;
  final String currency;

  bool get hasGaps =>
      sessionsWithoutIncomeCount > 0 || incomeWithoutHoursCount > 0;
}
