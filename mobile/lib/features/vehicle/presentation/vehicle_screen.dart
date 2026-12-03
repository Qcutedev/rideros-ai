import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_badge.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/app_cards.dart';
import '../../../core/widgets/status_views.dart';
import '../../../l10n/app_localizations.dart';
import '../../profile/domain/rider_profile.dart';
import '../../profile/presentation/profile_providers.dart';
import '../../profit/domain/profit_records.dart';
import '../../profit/presentation/widgets/minimum_progress_bar.dart';
import '../domain/vehicle_summary.dart';
import 'vehicle_providers.dart';

/// "รถของฉัน" (`/profile/vehicle`): what one more km costs (fuel + depreciation),
/// so the rider can tell a job below that rate does not cover the vehicle. Fixed
/// monthly costs are left out on purpose: taking a job does not change them.
class VehicleScreen extends ConsumerWidget {
  const VehicleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final summary = ref.watch(vehicleSummaryProvider).keepingData;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.vehicleTitle)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(vehicleSummaryProvider.future),
        child: PageColumn(
          child: ListView(
            padding: AppSpacing.screen,
            children: [
              AsyncValueView(
                value: summary,
                onRetry: () => ref.invalidate(vehicleSummaryProvider),
                loading: const SummarySkeleton(cards: 2),
                data: (s) => _Body(summary: s),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.summary});

  final VehicleSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final unit = summary.fuelUnit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CostCard(summary: summary),
        const SizedBox(height: AppSpacing.xl),
        SectionHeader(title: l10n.vehicleBreakdownSection),
        const SizedBox(height: AppSpacing.md),
        _Breakdown(summary: summary),
        const SizedBox(height: AppSpacing.xl),
        if (unit == null)
          Text(
            l10n.vehicleBicycleNote,
            key: const Key('vehicle.bicycle'),
            style: _muted(context),
          )
        else ...[
          SectionHeader(title: l10n.vehicleMeasuredSection(summary.windowDays)),
          const SizedBox(height: AppSpacing.md),
          _MeasuredCard(summary: summary, unit: unit),
        ],
      ],
    );
  }
}

TextStyle? _muted(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodyMedium?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

String _money(VehicleSummary s, Decimal value) =>
    Formats.currency(value, s.currency);

/// The headline: ฿X/km and the "jobs below ฿X/km do not cover the vehicle" line.
class _CostCard extends StatelessWidget {
  const _CostCard({required this.summary});

  final VehicleSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cost = summary.costPerKm;
    return ToneCard(
      key: const Key('vehicle.cost'),
      tone: AppTone.obsidian,
      radius: AppRadius.xl,
      child: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          if (cost == null) {
            return Column(
              key: const Key('vehicle.costUnknown'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.vehicleCostUnknownTitle,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  summary.fuelUnit == null
                      ? l10n.vehicleCostUnknownBicycle
                      : l10n.vehicleCostUnknownFuel,
                  style: _muted(context),
                ),
                const SizedBox(height: AppSpacing.lg),
                AppSecondaryButton(
                  key: const Key('vehicle.openProfile'),
                  label: l10n.vehicleOpenProfile,
                  onPressed: () => context.push(Routes.riderProfile),
                ),
              ],
            );
          }
          final price = _money(summary, cost);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.vehicleCostTitle, style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(
                l10n.vehicleCostValue(price),
                key: const Key('vehicle.costValue'),
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: context.semanticColors.accent,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.vehicleCostLine(price),
                key: const Key('vehicle.costLine'),
                style: theme.textTheme.titleMedium,
              ),
              if (summary.fuelUnit != null &&
                  summary.depreciationPerKm == null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  l10n.vehicleCostNoDepreciation,
                  key: const Key('vehicle.noDepreciation'),
                  style: _muted(context),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Text(l10n.vehicleCostNote, style: theme.textTheme.bodySmall),
            ],
          );
        },
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.summary});

  final VehicleSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    String perKm(Decimal? value) => value == null
        ? l10n.vehicleNotSet
        : l10n.vehicleCostValue(_money(summary, value));
    return TileGroup(
      tone: AppTone.sage,
      children: [
        if (summary.fuelUnit case final unit?)
          ListTile(
            key: const Key('vehicle.fuelCost'),
            leading: const Icon(Icons.local_gas_station_outlined),
            title: Text(
              unit == FuelUnit.kwh
                  ? l10n.vehicleFuelCostKwh
                  : l10n.vehicleFuelCostLiter,
            ),
            subtitle: Text(perKm(summary.fuelCostPerKm)),
            trailing: switch (summary.fuelCostSource) {
              FuelCostSource.measured => AppBadge(
                label: l10n.vehicleSourceMeasured,
              ),
              FuelCostSource.riderProfile => AppBadge(
                label: l10n.vehicleSourceProfile,
                tone: BadgeTone.neutral,
              ),
              null => null,
            },
          ),
        ListTile(
          key: const Key('vehicle.depreciation'),
          leading: const Icon(Icons.trending_down_rounded),
          title: Text(l10n.vehicleDepreciation),
          subtitle: Text(perKm(summary.depreciationPerKm)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push(Routes.riderProfile),
        ),
      ],
    );
  }
}

/// What the fills measured, or how much is still missing before they can.
class _MeasuredCard extends StatelessWidget {
  const _MeasuredCard({required this.summary, required this.unit});

  final VehicleSummary summary;
  final FuelUnit unit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final s = summary;
    final latestKm = s.latestOdometerKm;
    final latestOn = s.latestOdometerOn;
    return ToneCard(
      key: const Key('vehicle.measured'),
      tone: AppTone.mist,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...switch (s.measuredStatus) {
            MeasuredStatus.ok => [_Measured(summary: s, unit: unit)],
            MeasuredStatus.notEnoughFills => [
              Text(
                l10n.vehicleNeedFills(s.fillsMissing),
                key: const Key('vehicle.needFills'),
              ),
              const SizedBox(height: AppSpacing.sm),
              MinimumProgressBar(
                have: s.fillCount,
                need: s.minFills,
                barKey: const Key('vehicle.fillsProgress'),
              ),
            ],
            MeasuredStatus.notEnoughDistance => [
              Text(
                l10n.vehicleNeedDistance(Formats.grouped(s.distanceMissing)),
                key: const Key('vehicle.needDistance'),
              ),
              const SizedBox(height: AppSpacing.sm),
              MinimumProgressBar(
                have: s.distanceKm.floor().toBigInt().toInt(),
                need: s.minDistanceKm,
                barKey: const Key('vehicle.distanceProgress'),
              ),
            ],
            MeasuredStatus.notApplicable => const <Widget>[],
          },
          if (latestKm != null && latestOn != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.vehicleLatestOdometer(
                Formats.grouped(latestKm),
                Formats.date(latestOn, l10n.localeName),
              ),
              key: const Key('vehicle.latestOdometer'),
              style: _muted(context),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text(l10n.vehicleHowTo, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
          AppSecondaryButton(
            key: const Key('vehicle.addFill'),
            label: l10n.vehicleAddFill,
            onPressed: () =>
                context.push(Routes.expenseNew, extra: ExpenseCategory.fuel),
          ),
        ],
      ),
    );
  }
}

class _Measured extends ConsumerWidget {
  const _Measured({required this.summary, required this.unit});

  final VehicleSummary summary;
  final FuelUnit unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final economy = summary.kmPerUnit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (economy == null)
          Text(
            l10n.vehicleMissingQuantity,
            key: const Key('vehicle.missingQuantity'),
          )
        else
          Row(
            children: [
              Flexible(
                child: Text(
                  unit == FuelUnit.kwh
                      ? l10n.vehicleEconomyKwh(Formats.compact(economy))
                      : l10n.vehicleEconomyLiter(Formats.compact(economy)),
                  key: const Key('vehicle.economy'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppBadge(label: l10n.badgeEstimate, tone: BadgeTone.warning),
            ],
          ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          l10n.vehicleMeasuredFrom(
            summary.fillCount,
            Formats.grouped(summary.distanceKm),
          ),
          style: _muted(context),
        ),
        // The profile field is km per litre: an EV's km per kWh does not go there.
        if (economy != null && unit == FuelUnit.liter) ...[
          const SizedBox(height: AppSpacing.md),
          _UseInProfile(kmPerLiter: economy),
        ],
      ],
    );
  }
}

class _UseInProfile extends ConsumerWidget {
  const _UseInProfile({required this.kmPerLiter});

  final Decimal kmPerLiter;

  static final _max = maxDecimal(
    maxDigits: RiderProfileLimits.fuelKmPerLiter.maxDigits,
    places: RiderProfileLimits.fuelKmPerLiter.places,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final profile = ref.watch(riderProfileProvider).value;
    final submit = ref.watch(measuredEconomyFormProvider);
    if (profile == null || kmPerLiter > _max) return const SizedBox.shrink();
    if (profile.fuelKmPerLiter == kmPerLiter) {
      return Text(
        l10n.vehicleMatchesProfile,
        key: const Key('vehicle.matchesProfile'),
        style: _muted(context),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (submit case AsyncError(:final error)) ...[
          AppBanner.failure(
            context,
            error is AppFailure ? error : UnknownFailure(error),
            key: const Key('vehicle.useError'),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppPrimaryButton(
          key: const Key('vehicle.useInProfile'),
          label: l10n.vehicleUseInProfile,
          isLoading: submit.isLoading,
          onPressed: submit.isLoading
              ? null
              : () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final ok = await ref
                      .read(measuredEconomyFormProvider.notifier)
                      .save(profile, kmPerLiter);
                  if (ok) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.vehicleProfileUpdated)),
                    );
                  }
                },
        ),
      ],
    );
  }
}
