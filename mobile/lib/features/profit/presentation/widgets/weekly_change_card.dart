import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../core/errors/app_failure.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/status_views.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/weekly_change.dart';
import '../profit_labels.dart';
import '../profit_providers.dart';
import 'profit_metrics_view.dart';

/// "เทียบกับสัปดาห์ก่อน" (week view only): the change in net profit split into
/// money per reason (hours, revenue per hour, each expense category), plus the
/// records that make the figures wrong. Plain arithmetic from the server; no
/// advice.
class WeeklyChangeCard extends ConsumerWidget {
  const WeeklyChangeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final value = ref.watch(weeklyChangeProvider);
    return SectionCard(
      key: const Key('profit.weekly'),
      title: l10n.weeklyChangeTitle,
      child: switch (value) {
        AsyncData(:final value) => _Body(change: value),
        AsyncError(:final error) => AppBanner.failure(
          context,
          error is AppFailure ? error : UnknownFailure(error),
          key: const Key('weekly.error'),
        ),
        _ => const Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: SkeletonBox(height: 96),
        ),
      },
    );
  }
}

TextStyle? _muted(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodySmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

/// `2 – 3 พ.ย. 2026`, or one date.
String _range(AppLocalizations l10n, DateTime start, DateTime end) {
  final locale = l10n.localeName;
  if (start == end) return Formats.date(start, locale);
  return '${Formats.dayMonth(start, locale)} – ${Formats.date(end, locale)}';
}

/// `+฿135.00` / `-฿735.00` / `฿0.00`.
String _signed(Decimal value, String currency) {
  final sign = value > Decimal.zero
      ? '+'
      : value < Decimal.zero
      ? '-'
      : '';
  return '$sign${Formats.currency(value.abs(), currency)}';
}

class _Body extends StatelessWidget {
  const _Body({required this.change});

  final WeeklyChange change;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final muted = _muted(context);
    final previousRange = _range(
      l10n,
      change.previous.startDate,
      change.previous.endDate,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          change.partialWeek
              ? l10n.weeklyChangeAgainstPartial(previousRange)
              : l10n.weeklyChangeAgainst(previousRange),
          key: const Key('weekly.against'),
          style: muted,
        ),
        const SizedBox(height: AppSpacing.md),
        if (change.status == WeeklyChangeStatus.ok)
          _Explanation(change: change)
        else
          Text(switch (change.missing) {
            MissingWeek.previous => l10n.weeklyChangeMissingPrevious,
            MissingWeek.current => l10n.weeklyChangeMissingCurrent,
            _ => l10n.weeklyChangeMissingBoth,
          }, key: const Key('weekly.insufficient')),
        if (change.sessionsWithoutIncomeCount > 0) ...[
          const SizedBox(height: AppSpacing.md),
          _UnpaidSessions(change: change),
        ],
        if (change.incomeWithoutHoursCount > 0) ...[
          const SizedBox(height: AppSpacing.md),
          AppBanner(
            key: const Key('weekly.untimed'),
            tone: BannerTone.warning,
            message: l10n.weeklyChangeUntimedIncome(
              change.incomeWithoutHoursCount,
              change.incomeWithoutHoursDates
                  .map((d) => Formats.dayMonth(d, l10n.localeName))
                  .join(', '),
            ),
          ),
        ],
      ],
    );
  }
}

class _Explanation extends StatelessWidget {
  const _Explanation({required this.change});

  final WeeklyChange change;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = _muted(context);
    final delta = change.netProfitChange;
    final currency = change.currency;
    final amount = Formats.currency(delta.abs(), currency);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          delta > Decimal.zero
              ? l10n.weeklyChangeUp(amount)
              : delta < Decimal.zero
              ? l10n.weeklyChangeDown(amount)
              : l10n.weeklyChangeSame,
          key: const Key('weekly.headline'),
          style: AppTypography.figures(theme.textTheme.titleLarge)
              ?.copyWith(color: moneyColor(context, delta)),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          l10n.weeklyChangeFromTo(
            Formats.currency(change.previous.metrics.netProfit, currency),
            Formats.currency(change.current.metrics.netProfit, currency),
          ),
          key: const Key('weekly.net'),
          style: muted,
        ),
        for (final (i, c) in change.components.indexed) ...[
          if (i == 0) const SizedBox(height: AppSpacing.sm),
          const Divider(height: AppSpacing.lg),
          _Line(component: c, currency: currency, index: i),
        ],
        if (change.noWorkingHours) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            l10n.weeklyChangeNoHoursNote,
            key: const Key('weekly.noHours'),
            style: muted,
          ),
        ],
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.component,
    required this.currency,
    required this.index,
  });

  final ChangeComponent component;
  final String currency;
  final int index;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = component;
    String money(Decimal? v) => v == null ? '–' : Formats.currency(v, currency);
    final (label, detail) = switch (c.kind) {
      ChangeKind.hours => (
        l10n.weeklyChangeHours,
        l10n.weeklyChangeHoursDetail(
          c.previous == null ? '–' : Formats.compact(c.previous!),
          c.current == null ? '–' : Formats.compact(c.current!),
        ),
      ),
      ChangeKind.revenuePerHour => (
        l10n.weeklyChangeRevenuePerHour,
        l10n.weeklyChangeFromTo(money(c.previous), money(c.current)),
      ),
      ChangeKind.revenue => (
        l10n.weeklyChangeRevenue,
        l10n.weeklyChangeFromTo(money(c.previous), money(c.current)),
      ),
      ChangeKind.expense => (
        l10n.weeklyChangeExpense(
          c.category == null ? '' : expenseCategoryLabel(l10n, c.category!),
        ),
        l10n.weeklyChangeFromTo(money(c.previous), money(c.current)),
      ),
    };
    return Row(
      key: Key('weekly.line.$index'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(detail, style: _muted(context)),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Text(
          _signed(c.effect, currency),
          key: Key('weekly.effect.$index'),
          style: AppTypography.figures(theme.textTheme.titleSmall)?.copyWith(
            color: moneyColor(context, c.effect),
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _UnpaidSessions extends StatelessWidget {
  const _UnpaidSessions({required this.change});

  final WeeklyChange change;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppBanner(
          key: const Key('weekly.unpaid'),
          tone: BannerTone.warning,
          message: l10n.weeklyChangeUnpaidSessions(
            change.sessionsWithoutIncomeCount,
          ),
        ),
        if (change.sessionsWithoutIncome.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const Key('weekly.addIncome'),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, AppSizes.minTouch),
              ),
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.weeklyChangeAddIncome),
              onPressed: () => _showSessions(context, change),
            ),
          ),
      ],
    );
  }
}

/// Sessions without income; a tap opens a new income linked to that session.
/// On the root navigator, like the other sheets (over the tab bar).
Future<void> _showSessions(BuildContext context, WeeklyChange change) {
  final router = GoRouter.of(context);
  return showModalBottomSheet<void>(
    context: Navigator.of(context, rootNavigator: true).context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext);
      final theme = Theme.of(sheetContext);
      final locale = l10n.localeName;
      final shown = change.sessionsWithoutIncome;
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
        ),
        child: ListView(
          key: const Key('weekly.sheet'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.xl,
          ),
          children: [
            Text(
              l10n.weeklyChangeSheetTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.weeklyChangeSheetHint, style: _muted(sheetContext)),
            if (change.sessionsWithoutIncomeCount > shown.length) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                l10n.weeklyChangeSheetMore(
                  shown.length,
                  change.sessionsWithoutIncomeCount,
                ),
                key: const Key('weekly.sheetMore'),
                style: _muted(sheetContext),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            for (final s in shown)
              ListTile(
                key: Key('weekly.session.${s.id}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.timer_outlined),
                title: Text(Formats.date(s.startedAt, locale)),
                subtitle: Text(timeRangeLabel(l10n, s.startedAt, s.endedAt)),
                trailing: const Icon(Icons.add_rounded),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  router.push(Routes.incomeForSession(s.id));
                },
              ),
          ],
        ),
      );
    },
  );
}
