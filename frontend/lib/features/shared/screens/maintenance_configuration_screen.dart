import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/models/flat_model.dart';
import '../../../data/society_provider.dart';
import '../../../data/society_repository.dart';

class MaintenanceConfigurationScreen extends StatefulWidget {
  const MaintenanceConfigurationScreen({super.key});

  @override
  State<MaintenanceConfigurationScreen> createState() =>
      _MaintenanceConfigurationScreenState();
}

class _MaintenanceConfigurationScreenState
    extends State<MaintenanceConfigurationScreen> {
  final _rateControllers = <String, TextEditingController>{
    '1BHK': TextEditingController(),
    '2BHK': TextEditingController(),
  };
  final List<_AreaRateDraft> _areaRates = [];
  final _defaultController = TextEditingController();
  final _parkingController = TextEditingController();
  final _flatMaintenanceController = TextEditingController();
  final _flatParkingController = TextEditingController();
  String? _selectedFlatNumber;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    final repo = SocietyProvider.read(context);
    for (final entry in _rateControllers.entries) {
      entry.value.text = '${repo.maintenanceRates[entry.key] ?? 0}';
    }
    _defaultController.text = '${repo.defaultMaintenanceRate}';
    _parkingController.text = '${repo.parkingMaintenanceRate}';
    _selectedFlatNumber = repo.flats.first.flatNumber;
    _loadFlatOverrides(repo);
    if (repo.areaMaintenanceRates.isEmpty) {
      _areaRates.addAll([
        _AreaRateDraft(minimumArea: '0', maximumArea: '700'),
        _AreaRateDraft(minimumArea: '701', maximumArea: '950'),
        _AreaRateDraft(minimumArea: '951'),
      ]);
    } else {
      _areaRates.addAll(
        repo.areaMaintenanceRates.map(
          (rate) => _AreaRateDraft(
            minimumArea: '${rate.minimumAreaSqFt}',
            maximumArea: rate.maximumAreaSqFt?.toString() ?? '',
            amount: '${rate.amount}',
          ),
        ),
      );
    }
    _initialized = true;
  }

  void _loadFlatOverrides(SocietyRepository repo) {
    final flatNumber = _selectedFlatNumber;
    if (flatNumber == null) return;
    _flatMaintenanceController.text =
        repo.flatMaintenanceOverrides[flatNumber]?.toString() ?? '';
    _flatParkingController.text =
        repo.parkingOverrides[flatNumber]?.toString() ?? '';
  }

  @override
  void dispose() {
    for (final controller in _rateControllers.values) {
      controller.dispose();
    }
    for (final rate in _areaRates) {
      rate.dispose();
    }
    _defaultController.dispose();
    _parkingController.dispose();
    _flatMaintenanceController.dispose();
    _flatParkingController.dispose();
    super.dispose();
  }

  double? _parseAmount(
    TextEditingController controller, {
    bool blankIsNull = false,
  }) {
    final value = controller.text.trim();
    if (blankIsNull && value.isEmpty) return null;
    return double.tryParse(value);
  }

  void _addAreaSlab() {
    setState(() => _areaRates.add(_AreaRateDraft()));
  }

  Future<void> _save() async {
    final repo = SocietyProvider.read(context);
    final rates = {
      for (final entry in _rateControllers.entries)
        entry.key: _parseAmount(entry.value) ?? -1,
    };
    final defaultRate = _parseAmount(_defaultController) ?? -1;
    final parkingRate = _parseAmount(_parkingController) ?? -1;
    final flatMaintenance = _parseAmount(
      _flatMaintenanceController,
      blankIsNull: true,
    );
    final flatParking = _parseAmount(_flatParkingController, blankIsNull: true);
    final areaRates = <AreaMaintenanceRate>[];
    var invalidAreaRate = false;
    for (final draft in _areaRates) {
      final rawAmount = draft.amount.text.trim();
      if (rawAmount.isEmpty) continue;
      final amount = double.tryParse(rawAmount);
      if (amount == null || !amount.isFinite || amount < 0) {
        invalidAreaRate = true;
        continue;
      }
      if (amount == 0) continue;

      final minimum = int.tryParse(draft.minimumArea.text.trim());
      final rawMaximum = draft.maximumArea.text.trim();
      final maximum = rawMaximum.isEmpty ? null : int.tryParse(rawMaximum);
      if (minimum == null ||
          minimum < 0 ||
          (rawMaximum.isNotEmpty && (maximum == null || maximum < minimum))) {
        invalidAreaRate = true;
        continue;
      }
      areaRates.add(
        AreaMaintenanceRate(
          minimumAreaSqFt: minimum,
          maximumAreaSqFt: maximum,
          amount: amount,
        ),
      );
    }
    if (rates.values.any((rate) => !rate.isFinite || rate < 0) ||
        !defaultRate.isFinite ||
        defaultRate < 0 ||
        !parkingRate.isFinite ||
        parkingRate < 0 ||
        (flatMaintenance != null &&
            (!flatMaintenance.isFinite || flatMaintenance < 0)) ||
        (flatParking != null && (!flatParking.isFinite || flatParking < 0)) ||
        invalidAreaRate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter valid amounts and non-overlapping area ranges.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Save maintenance rates?'),
        content: const Text(
          'New rates apply to future bills only. Existing bills keep their saved amounts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Review'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save Changes'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      repo.saveMaintenanceConfiguration(
        ratesByType: rates,
        defaultRate: defaultRate,
        areaRates: areaRates,
        parkingRate: parkingRate,
        flatNumber: _selectedFlatNumber!,
        flatMaintenanceOverride: flatMaintenance,
        flatParkingOverride: flatParking,
      );
    } on ArgumentError catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message.toString())));
      return;
    }
    Navigator.of(context).pop();
  }

  double _previewMaintenance(SocietyRepository repo, FlatModel flat) {
    final flatOverride = flat.flatNumber == _selectedFlatNumber
        ? _parseAmount(_flatMaintenanceController, blankIsNull: true)
        : repo.flatMaintenanceOverrides[flat.flatNumber];
    if (flatOverride != null) return flatOverride;

    for (final rate in _areaRates) {
      final minimum = int.tryParse(rate.minimumArea.text.trim());
      final rawMaximum = rate.maximumArea.text.trim();
      final maximum = rawMaximum.isEmpty ? null : int.tryParse(rawMaximum);
      final amount = _parseAmount(rate.amount);
      if (minimum != null &&
          amount != null &&
          amount > 0 &&
          flat.carpetAreaSqFt >= minimum &&
          (maximum == null || flat.carpetAreaSqFt <= maximum)) {
        return amount;
      }
    }
    return _parseAmount(_rateControllers[flat.type]!) ??
        _parseAmount(_defaultController) ??
        0;
  }

  double _previewParking(SocietyRepository repo, FlatModel flat) {
    if (!flat.hasParking) return 0;
    if (flat.flatNumber == _selectedFlatNumber) {
      final override = _parseAmount(_flatParkingController, blankIsNull: true);
      if (override != null) return override;
    } else {
      final override = repo.parkingOverrides[flat.flatNumber];
      if (override != null) return override;
    }
    return _parseAmount(_parkingController) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final repo = SocietyProvider.of(context);
    final selectedFlat = repo.flats.firstWhere(
      (flat) => flat.flatNumber == _selectedFlatNumber,
      orElse: () => repo.flats.first,
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Maintenance Configuration',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _sectionCard(
                  title: 'Monthly maintenance by flat type',
                  subtitle: 'Used when no area slab or flat override applies.',
                  children: [
                    for (final type in ['1BHK', '2BHK'])
                      _amountField(
                        controller: _rateControllers[type]!,
                        label: '$type monthly rate',
                      ),
                    _amountField(
                      controller: _defaultController,
                      label: 'Default society rate',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  title: 'Optional area-based rates',
                  subtitle:
                      'Add any area bands needed. Leave the amount blank to keep a slab inactive; area rates take priority over flat type.',
                  children: [
                    for (var index = 0; index < _areaRates.length; index++)
                      _areaSlabEditor(index),
                    OutlinedButton.icon(
                      onPressed: _addAreaSlab,
                      icon: const Icon(Icons.add),
                      label: const Text('Add area slab'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  title: 'Independent parking maintenance',
                  subtitle:
                      'Only flats with an allocated parking space are charged.',
                  children: [
                    _amountField(
                      controller: _parkingController,
                      label: 'Monthly charge per parking space',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  title: 'Flat-specific overrides',
                  subtitle:
                      'Leave an override blank to use the applicable society rate.',
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _selectedFlatNumber,
                      decoration: const InputDecoration(labelText: 'Flat'),
                      items: repo.flats
                          .map(
                            (flat) => DropdownMenuItem(
                              value: flat.flatNumber,
                              child: Text(
                                '${flat.flatNumber} · ${flat.type} · ${flat.carpetAreaSqFt} sq.ft',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _selectedFlatNumber = value;
                          _loadFlatOverrides(repo);
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    _amountField(
                      controller: _flatMaintenanceController,
                      label: 'This flat’s monthly maintenance override',
                      allowBlank: true,
                    ),
                    _amountField(
                      controller: _flatParkingController,
                      label: selectedFlat.hasParking
                          ? 'This space’s monthly parking override'
                          : 'Parking override · no space allocated',
                      allowBlank: true,
                      enabled: selectedFlat.hasParking,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  title: 'Per-flat amount preview',
                  subtitle:
                      'Shows how the current draft rates resolve for each flat.',
                  children: [
                    for (final flat in repo.flats)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${flat.flatNumber} · ${flat.type} · ${flat.carpetAreaSqFt} sq.ft',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(
                              AppFormatters.formatCurrency(
                                _previewMaintenance(repo, flat),
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppColors.navy,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              flat.hasParking
                                  ? '+ ${AppFormatters.formatCurrency(_previewParking(repo, flat))} parking'
                                  : 'No parking',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _save,
                      child: const Text('Save Changes'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppColors.navy,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _areaSlabEditor(int index) {
    final rate = _areaRates[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: rate.minimumArea,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Min sq.ft',
                    hintText: '0',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: rate.maximumArea,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Max sq.ft',
                    hintText: 'No limit',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                tooltip: 'Remove area slab',
                onPressed: () {
                  setState(() {
                    _areaRates.removeAt(index).dispose();
                  });
                },
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          _amountField(
            controller: rate.amount,
            label: 'Monthly rate for this area slab',
            allowBlank: true,
          ),
        ],
      ),
    );
  }

  Widget _amountField({
    required TextEditingController controller,
    required String label,
    bool allowBlank = false,
    bool enabled = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        enabled: enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          prefixText: '₹ ',
          hintText: allowBlank ? 'Not set' : '0',
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
  }
}

class _AreaRateDraft {
  _AreaRateDraft({
    String minimumArea = '',
    String maximumArea = '',
    String amount = '',
  }) : minimumArea = TextEditingController(text: minimumArea),
       maximumArea = TextEditingController(text: maximumArea),
       amount = TextEditingController(text: amount);

  final TextEditingController minimumArea;
  final TextEditingController maximumArea;
  final TextEditingController amount;

  void dispose() {
    minimumArea.dispose();
    maximumArea.dispose();
    amount.dispose();
  }
}
