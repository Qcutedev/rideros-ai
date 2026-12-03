import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/clock.dart';
import '../../../core/utils/date_json.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/form_widgets.dart';
import '../../../l10n/app_localizations.dart';
import '../../vehicle/domain/vehicle_summary.dart';
import '../../vehicle/presentation/vehicle_providers.dart';
import '../domain/profit_records.dart';
import 'profit_labels.dart';
import 'profit_providers.dart';

/// `/expenses/new` and `/expenses/:id`. A fuel record also takes the quantity
/// filled and the odometer reading (both optional), which "My vehicle" measures
/// the real cost per km from.
class ExpenseFormScreen extends ConsumerWidget {
  const ExpenseFormScreen({this.id, this.initialCategory, super.key});

  /// `null` = new record.
  final String? id;

  /// Preselected category of a new record ("My vehicle" opens it on fuel).
  final ExpenseCategory? initialCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = this.id;
    if (id == null) return _ExpenseForm(initialCategory: initialCategory);
    return RecordLoader<Expense>(
      provider: expenseDetailProvider(id),
      title: l10n.expenseEditTitle,
      onRetry: () => ref.invalidate(expenseDetailProvider(id)),
      builder: (expense) => _ExpenseForm(initial: expense),
    );
  }
}

class _ExpenseForm extends ConsumerStatefulWidget {
  const _ExpenseForm({this.initial, this.initialCategory});

  final Expense? initial;
  final ExpenseCategory? initialCategory;

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  final _formKey = GlobalKey<FormState>();
  late final Expense? _initial = widget.initial;
  late final _amount = TextEditingController(text: fieldText(_initial?.amount));
  late final _description = TextEditingController(text: _initial?.description);
  late final _quantity = TextEditingController(
    text: fieldText(_initial?.quantity),
  );
  late final _odometer = TextEditingController(
    text: fieldText(_initial?.odometerKm),
  );
  late DateTime _date =
      _initial?.occurredOn ?? dateOnly(ref.read(clockProvider)());
  late ExpenseCategory? _category =
      _initial?.category ?? widget.initialCategory;

  /// Shown on fuel, except for a bicycle (nothing is filled). While the vehicle
  /// is unknown (loading, offline) they show with litres; a record that already
  /// has readings keeps them visible so they can be cleared.
  bool _showFuelFields(VehicleSummary? vehicle) =>
      _category == ExpenseCategory.fuel &&
      (vehicle == null ||
          vehicle.fuelUnit != null ||
          _initial?.quantity != null ||
          _initial?.odometerKm != null);

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _quantity.dispose();
    _odometer.dispose();
    super.dispose();
  }

  VehicleSummary? _vehicle() => _category == ExpenseCategory.fuel
      ? ref.read(vehicleSummaryProvider).value
      : null;

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final l10n = AppLocalizations.of(context);
    // Hidden fields send null: a record moved off fuel drops its readings.
    final fuel = _showFuelFields(_vehicle());
    final saved = await ref
        .read(expenseFormProvider.notifier)
        .save(
          _initial?.id,
          ExpenseInput(
            occurredOn: _date,
            category: _category!,
            amount: parseDecimalInput(_amount.text)!,
            description: optionalTextOf(_description),
            quantity: fuel ? parseDecimalInput(_quantity.text) : null,
            odometerKm: fuel ? parseDecimalInput(_odometer.text) : null,
          ),
        );
    if (saved != null && mounted) {
      closeForm(context, saved.queued ? l10n.recordQueued : l10n.recordSaved);
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    if (!await confirmDelete(context)) return;
    final ok = await ref
        .read(expenseFormProvider.notifier)
        .delete(_initial!.id);
    if (ok && mounted) closeForm(context, l10n.recordDeleted);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final v = Validators(l10n);
    final submit = ref.watch(expenseFormProvider);
    final busy = submit.isLoading;
    final today = dateOnly(ref.watch(clockProvider)());
    // Fetched only for fuel: the unit and the latest reading as a hint.
    final vehicle = _category == ExpenseCategory.fuel
        ? ref.watch(vehicleSummaryProvider).value
        : null;
    final showFuel = _showFuelFields(vehicle);

    return RecordFormScaffold(
      keyPrefix: 'expense',
      title: _initial == null ? l10n.expenseAdd : l10n.expenseEditTitle,
      formKey: _formKey,
      submit: submit,
      onSave: _save,
      onDelete: _initial == null ? null : _delete,
      fields: [
        DateField(
          key: const Key('expense.date'),
          label: l10n.fieldDate,
          value: _date,
          lastDate: today,
          enabled: !busy,
          onChanged: (date) => setState(() => _date = date),
        ),
        LabeledField(
          label: l10n.expenseCategoryLabel,
          child: DropdownButtonFormField<ExpenseCategory>(
            key: const Key('expense.category'),
            // Same text size as the other inputs (default is titleMedium).
            style: Theme.of(context).textTheme.bodyLarge,
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.category_outlined),
            ),
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (value) =>
                value == null ? l10n.validationRequired : null,
            items: [
              for (final category in ExpenseCategory.values)
                DropdownMenuItem(
                  value: category,
                  child: Text(expenseCategoryLabel(l10n, category)),
                ),
            ],
            onChanged: busy
                ? null
                : (value) => setState(() => _category = value),
          ),
        ),
        AppTextField(
          key: const Key('expense.amount'),
          controller: _amount,
          label: l10n.fieldAmount,
          keyboardType: decimalKeyboard,
          prefixIcon: Icons.payments_outlined,
          enabled: !busy,
          validator: (value) => v.requiredDecimal(
            value,
            maxDigits: ProfitLimits.money.maxDigits,
            places: ProfitLimits.money.places,
          ),
        ),
        if (showFuel) ...[
          AppTextField(
            key: const Key('expense.quantity'),
            controller: _quantity,
            label: vehicle?.fuelUnit == FuelUnit.kwh
                ? l10n.expenseQuantityKwh
                : l10n.expenseQuantityLiter,
            helperText: l10n.commonOptional,
            keyboardType: decimalKeyboard,
            prefixIcon: Icons.local_gas_station_outlined,
            enabled: !busy,
            validator: (value) => v.optionalDecimal(
              value,
              maxDigits: ProfitLimits.fuelQuantity.maxDigits,
              places: ProfitLimits.fuelQuantity.places,
              positive: true,
            ),
          ),
          AppTextField(
            key: const Key('expense.odometer'),
            controller: _odometer,
            label: l10n.expenseOdometerLabel,
            helperText: switch (vehicle) {
              VehicleSummary(
                latestOdometerKm: final km?,
                latestOdometerOn: final on?,
              ) =>
                l10n.expenseOdometerLatest(
                  Formats.grouped(km),
                  Formats.dayMonth(on, l10n.localeName),
                ),
              _ => l10n.expenseOdometerHelper,
            },
            keyboardType: decimalKeyboard,
            prefixIcon: Icons.speed_outlined,
            enabled: !busy,
            validator: (value) => v.optionalDecimal(
              value,
              maxDigits: ProfitLimits.odometerKm.maxDigits,
              places: ProfitLimits.odometerKm.places,
            ),
          ),
        ],
        AppTextField(
          key: const Key('expense.description'),
          controller: _description,
          label: l10n.expenseDescriptionLabel,
          helperText: l10n.commonOptional,
          maxLength: ProfitLimits.notesMaxLength,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          enabled: !busy,
          validator: (value) =>
              v.optionalText(value, max: ProfitLimits.notesMaxLength),
        ),
      ],
    );
  }
}
