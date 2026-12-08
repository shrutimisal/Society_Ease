import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';

class FlatDirectoryPage extends StatefulWidget {
  const FlatDirectoryPage({
    super.key,
    required this.repository,
    required this.societyId,
    required this.role,
    required this.canEditRates,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final String role;
  final bool canEditRates;
  final VoidCallback onChanged;

  @override
  State<FlatDirectoryPage> createState() => _FlatDirectoryPageState();
}

class _FlatDirectoryPageState extends State<FlatDirectoryPage> {
  late Future<_FlatDirectoryData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_FlatDirectoryData> _load() async {
    final flats = await widget.repository.listFlats(
      widget.societyId,
      role: widget.role,
    );
    final config = await widget.repository.getMaintenanceConfig(
      widget.societyId,
      role: widget.role,
    );
    return _FlatDirectoryData(flats: flats, config: config);
  }

  Future<void> _editRates(FinanceFlat flat) async {
    final overrides = await showDialog<_FlatOverrides>(
      context: context,
      builder: (context) => _FlatOverrideDialog(flat: flat),
    );
    if (overrides == null || !mounted) return;
    try {
      await widget.repository.updateFlatChargeOverrides(
        widget.societyId,
        flat.id,
        role: widget.role,
        maintenanceRateOverride: overrides.maintenance,
        parkingChargeOverride: overrides.parking,
        clearMaintenanceOverride: overrides.maintenance == null,
        clearParkingOverride: overrides.parking == null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Flat rate overrides saved.')),
      );
      setState(() => _future = _load());
      widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_FlatDirectoryData>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const FinanceLoadingState(label: 'Loading flat directory…');
      }
      if (snapshot.hasError) {
        return FinanceErrorState(
          error: snapshot.error!,
          onRetry: () => setState(() => _future = _load()),
        );
      }
      final data = snapshot.data!;
      if (data.flats.isEmpty) {
        return const FinanceEmptyState(
          title: 'No flats found',
          message: 'No flat records are available in this society.',
          icon: Icons.apartment_outlined,
        );
      }
      return RefreshIndicator(
        onRefresh: () async {
          final future = _load();
          setState(() => _future = future);
          await future;
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${data.flats.length} flats',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final flat in data.flats)
              _FlatDirectoryCard(
                flat: flat,
                config: data.config,
                canEditRates: widget.canEditRates,
                onEditRates: () => _editRates(flat),
              ),
          ],
        ),
      );
    },
  );
}

class _FlatDirectoryData {
  const _FlatDirectoryData({required this.flats, required this.config});

  final List<FinanceFlat> flats;
  final MaintenanceConfig config;
}

class _FlatDirectoryCard extends StatelessWidget {
  const _FlatDirectoryCard({
    required this.flat,
    required this.config,
    required this.canEditRates,
    required this.onEditRates,
  });

  final FinanceFlat flat;
  final MaintenanceConfig config;
  final bool canEditRates;
  final VoidCallback onEditRates;

  @override
  Widget build(BuildContext context) {
    final area = flat.areaSqFt;
    final method = config.maintenanceMethod?.trim().toLowerCase();
    final maintenance = maintenanceAmountForFlat(flat, config);
    final maintenanceSource = switch (method) {
      'fixed_per_flat' => 'fixed monthly amount',
      'by_bhk' => 'BHK rate',
      null || '' =>
        flat.maintenanceRateOverride == null ? 'society rate' : 'flat override',
      _ => 'configured rate',
    };
    final parking = flat.hasParking
        ? flat.parkingChargeOverride ?? config.parkingPerSlot
        : 0.0;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${flat.wing}-${flat.flatNumber}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (flat.flatType != null) flat.flatType!,
                if (area != null) '${area.toStringAsFixed(0)} sq.ft.',
                if (flat.floor != null) 'Floor ${flat.floor}',
              ].join(' · '),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Text(
              flat.hasParking
                  ? 'Parking ${flat.parkingNumber} · ${financeMoney(parking)}/month'
                  : 'No parking allocated',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            if (maintenance != null) ...[
              const SizedBox(height: 4),
              Text(
                'Maintenance preview ${financeMoney(maintenance)}/month'
                ' · $maintenanceSource',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (method == 'by_bhk') ...[
              const SizedBox(height: 4),
              Text(
                'Maintenance preview unavailable · no matching BHK rate',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ],
            if (canEditRates) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onEditRates,
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('Edit flat rates'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FlatOverrides {
  const _FlatOverrides({this.maintenance, this.parking});

  final double? maintenance;
  final double? parking;
}

class _FlatOverrideDialog extends StatefulWidget {
  const _FlatOverrideDialog({required this.flat});

  final FinanceFlat flat;

  @override
  State<_FlatOverrideDialog> createState() => _FlatOverrideDialogState();
}

class _FlatOverrideDialogState extends State<_FlatOverrideDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _maintenance = TextEditingController(
    text: widget.flat.maintenanceRateOverride?.toString() ?? '',
  );
  late final _parking = TextEditingController(
    text: widget.flat.parkingChargeOverride?.toString() ?? '',
  );

  @override
  void dispose() {
    _maintenance.dispose();
    _parking.dispose();
    super.dispose();
  }

  String? _validateAmount(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final amount = double.tryParse(value);
    if (amount == null || !amount.isFinite || amount < 0 || amount > 1000000) {
      return 'Enter an amount from 0 to 1,000,000';
    }
    return null;
  }

  double? _amount(String value) =>
      value.trim().isEmpty ? null : double.parse(value.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('Flat ${widget.flat.wing}-${widget.flat.flatNumber} rates'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Set per-square-foot maintenance and monthly parking overrides. Leave a field blank to use the society rate.',
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _maintenance,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            decoration: const InputDecoration(
              labelText: 'Maintenance rate override / sq.ft.',
            ),
            validator: _validateAmount,
          ),
          const SizedBox(height: 12),
          if (widget.flat.hasParking)
            TextFormField(
              controller: _parking,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
              ],
              decoration: const InputDecoration(
                labelText: 'Monthly parking override',
              ),
              validator: _validateAmount,
            )
          else
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('No parking space is allocated to this flat.'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          Navigator.pop(
            context,
            _FlatOverrides(
              maintenance: _amount(_maintenance.text),
              parking: widget.flat.hasParking ? _amount(_parking.text) : null,
            ),
          );
        },
        child: const Text('Save rates'),
      ),
    ],
  );
}

class MaintenanceConfigurationPage extends StatelessWidget {
  const MaintenanceConfigurationPage({
    super.key,
    required this.repository,
    required this.societyId,
    required this.role,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final String role;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => FutureBuilder<MaintenanceConfig>(
    future: repository.getMaintenanceConfig(societyId, role: role),
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const FinanceLoadingState(label: 'Loading rate configuration…');
      }
      if (snapshot.hasError) {
        return FinanceErrorState(error: snapshot.error!, onRetry: onChanged);
      }
      return _MaintenanceConfigurationForm(
        key: ValueKey(snapshot.data),
        repository: repository,
        societyId: societyId,
        role: role,
        config: snapshot.data!,
        onChanged: onChanged,
      );
    },
  );
}

class _MaintenanceConfigurationForm extends StatefulWidget {
  const _MaintenanceConfigurationForm({
    super.key,
    required this.repository,
    required this.societyId,
    required this.role,
    required this.config,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final String role;
  final MaintenanceConfig config;
  final VoidCallback onChanged;

  @override
  State<_MaintenanceConfigurationForm> createState() =>
      _MaintenanceConfigurationFormState();
}

class _MaintenanceConfigurationFormState
    extends State<_MaintenanceConfigurationForm> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _controllers = {
    'maintenancePerSqFt': _controller(widget.config.maintenancePerSqFt),
    'parkingPerSlot': _controller(widget.config.parkingPerSlot),
    'waterPerSqFt': _controller(widget.config.waterPerSqFt),
    'sinkingFundPerSqFt': _controller(widget.config.sinkingFundPerSqFt),
    'repairFundPerSqFt': _controller(widget.config.repairFundPerSqFt),
    'otherPerFlat': _controller(widget.config.otherPerFlat),
    'dueDay': _controller(widget.config.dueDay),
  };
  bool _saving = false;

  TextEditingController _controller(Object value) =>
      TextEditingController(text: value.toString());

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _validateRate(String? value) {
    final parsed = double.tryParse(value?.trim() ?? '');
    if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 1000000) {
      return 'Enter a value from 0 to 1,000,000';
    }
    return null;
  }

  String? _validateDueDay(String? value) {
    final parsed = int.tryParse(value?.trim() ?? '');
    if (parsed == null || parsed < 1 || parsed > 28) {
      return 'Use a day from 1 to 28';
    }
    return null;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final updates = <String, Object>{
        for (final entry in _controllers.entries)
          entry.key: entry.key == 'dueDay'
              ? int.parse(entry.value.text.trim())
              : double.parse(entry.value.text.trim()),
      };
      await widget.repository.updateMaintenanceConfig(
        widget.societyId,
        updates,
        role: widget.role,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Society rates saved.')));
      widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _formKey,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(
          'Society maintenance rates',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'Rates are applied by the server to each flat’s area. Flat-specific overrides are managed from the flat directory. Generated bills keep a fixed calculation snapshot.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 20),
        _RateField(
          controller: _controllers['maintenancePerSqFt']!,
          label: 'Maintenance per sq.ft.',
          validator: _validateRate,
        ),
        _RateField(
          controller: _controllers['parkingPerSlot']!,
          label: 'Monthly parking per slot',
          validator: _validateRate,
        ),
        _RateField(
          controller: _controllers['waterPerSqFt']!,
          label: 'Water per sq.ft.',
          validator: _validateRate,
        ),
        _RateField(
          controller: _controllers['sinkingFundPerSqFt']!,
          label: 'Sinking fund per sq.ft.',
          validator: _validateRate,
        ),
        _RateField(
          controller: _controllers['repairFundPerSqFt']!,
          label: 'Repair fund per sq.ft.',
          validator: _validateRate,
        ),
        _RateField(
          controller: _controllers['otherPerFlat']!,
          label: 'Other monthly charge per flat',
          validator: _validateRate,
        ),
        _RateField(
          controller: _controllers['dueDay']!,
          label: 'Monthly due day (1–28)',
          validator: _validateDueDay,
          decimal: false,
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save changes'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _saving ? null : widget.onChanged,
          child: const Text('Cancel changes'),
        ),
      ],
    ),
  );
}

class _RateField extends StatelessWidget {
  const _RateField({
    required this.controller,
    required this.label,
    required this.validator,
    this.decimal = true,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?) validator;
  final bool decimal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          decimal ? RegExp(r'^\d*\.?\d{0,2}') : RegExp(r'^\d{0,2}'),
        ),
      ],
      decoration: InputDecoration(
        labelText: label,
        prefixText: decimal ? '₹ ' : null,
      ),
      validator: validator,
    ),
  );
}

class AccountPage extends StatelessWidget {
  const AccountPage({
    super.key,
    required this.membership,
    required this.user,
    required this.onSignOut,
  });

  final SocietyMembership membership;
  final AuthUser user;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      CircleAvatar(
        radius: 32,
        backgroundColor: AppColors.blueSoft,
        child: Text(
          user.fullName.isEmpty ? '?' : user.fullName[0].toUpperCase(),
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(color: AppColors.blue),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        user.fullName,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text(
        user.email ?? 'Email not provided',
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
      ),
      const SizedBox(height: 24),
      _ProfileLine(label: 'Society', value: membership.societyName),
      _ProfileLine(label: 'Role', value: membership.role),
      if (membership.flatNumber != null)
        _ProfileLine(
          label: 'Flat',
          value: '${membership.wing ?? ''}-${membership.flatNumber}',
        ),
      const SizedBox(height: 24),
      OutlinedButton.icon(
        onPressed: onSignOut,
        icon: const Icon(Icons.logout_outlined),
        label: const Text('Sign out'),
      ),
    ],
  );
}

class _ProfileLine extends StatelessWidget {
  const _ProfileLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label, style: Theme.of(context).textTheme.bodySmall),
    subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge),
  );
}
